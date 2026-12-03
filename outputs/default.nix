{
  config,
  inputs,
  lib,
  ...
}:
let
  # 当前仓库明确支持的 target systems。
  # why: flake-parts 的 perSystem 会基于这里展开；每个条目都会实例化一套 nixpkgs，
  #   所以只列真正有节点的平台（aarch64-linux 随 nixos-avf 一起移除）。
  supportedSystems = [
    "aarch64-darwin"
    "x86_64-linux"
  ];

  # 仓库内自定义 lib，供 hosts/modules/home 共享。
  mylib = import ../lib { inherit lib; };
  inherit (config) globals;
  customPkgsOverlay = import ../pkgs/overlay.nix;

  # pkgs 构造策略统一收口在这里，避免各 host 重复写 import 配置。
  # 注意：
  # - overlays 统一在这里注入，避免各 host 重复写。
  # - allowUnfree / allowBroken 等策略也统一收口在这里。
  # - 默认使用 rolling；需要 stable 的 host 通过 hostMeta.nixpkgsChannel 显式声明。
  mkPkgsFrom =
    nixpkgsInput: system:
    import nixpkgsInput {
      inherit system;
      config = {
        allowUnfree = true;
        nvidia.acceptLicense = true;
        # 默认禁止 broken packages。
        # Why: broken package 应该是显式例外，而不是整仓默认吞掉风险信号。
        allowBroken = false;

        # gtk2（pname "gtk+"）已被 nixpkgs 标记 broken（计划 27.05 移除），
        # 但 legacy NVIDIA 470 的 nvidia-settings 仍依赖它。按上游建议定点降级为
        # warning；等 nvidia-settings 迁到 gtk3/gtk4 后删除。
        # https://github.com/NixOS/nixpkgs/issues/410814
        problems.handlers."gtk+".broken = "warn";

        enableParallelBuilding = true;
        buildManPages = false;
        buildDocs = false;
      };
      overlays = [
        customPkgsOverlay
        inputs.mcp-servers-nix.overlays.default
        # WowType（fcitx5 addon）用 overlay 而不是 inputs.wowtype.packages.${system}：
        # 它被 fcitx5 进程加载，必须和宿主同一份 pkgs 里的 fcitx5 同源；按 host 切
        # stable/rolling 时 packages.${system} 会拿另一份 nixpkgs 的 fcitx5。
        inputs.wowtype.overlays.default
      ];
    };

  mkPkgs = mkPkgsFrom inputs.nixpkgs;

  # host-level channel policy：这里只切 package set，不切 NixOS module system。
  # NixOS modules 仍来自主 inputs.nixpkgs；HM 通过 useGlobalPkgs 复用同一套 pkgs。
  mkPkgsForHost =
    system: hostMeta:
    let
      channel = hostMeta.nixpkgsChannel or "rolling";
      inherit (hostMeta) hostName;
      inputsByChannel = {
        rolling = inputs.nixpkgs;
        stable = inputs.nixpkgs-stable;
      };
      nixpkgsInput =
        if builtins.hasAttr channel inputsByChannel then
          inputsByChannel.${channel}
        else
          throw "Unsupported nixpkgsChannel '${channel}' for host '${hostName}'";
    in
    mkPkgsFrom nixpkgsInput system;

  # 共享给 nixos/darwin/home modules 的基础 specialArgs。
  # 注意：这里是默认 rolling pkgs；NixOS host 会在 mkSpecialArgs 中按 host metadata 覆写。
  genSpecialArgs = system: {
    inherit inputs mylib globals;
    pkgs = mkPkgs system;
  };

  # host-aware specialArgs：在基础 specialArgs 之上补齐当前主机的身份信息。
  # why: user/time/networking 等主机差异数据不应散落在各模块里手写。
  mkSpecialArgs =
    system: hostMeta:
    (genSpecialArgs system)
    // {
      inherit hostMeta;
      userMeta = globals.identity.user;
      mail = globals.identity.user.mail or null;
      timeMeta = globals.identity.time;
      editorMeta = globals.identity.editor;
      stateVersion = hostMeta.stateVersion or "24.11";
      pkgs = mkPkgsForHost system hostMeta;
    };

  # 将多个 host 输出合并为一份标准输出结构。
  # host 输出只含配置/deploy 节点；apps/packages 由 flake 层自己提供。
  mergeHostOutputs = outputs: {
    darwinConfigurations = lib.attrsets.mergeAttrsList (
      map (it: it.darwinConfigurations or { }) outputs
    );
    deploy = {
      nodes = lib.attrsets.mergeAttrsList (map (it: it.deploy.nodes or { }) outputs);
    };
    nixosConfigurations = lib.attrsets.mergeAttrsList (map (it: it.nixosConfigurations or { }) outputs);
    # sm-vps 平行轨
    homeConfigurations = lib.attrsets.mergeAttrsList (map (it: it.homeConfigurations or { }) outputs);
    systemConfigs = lib.attrsets.mergeAttrsList (map (it: it.systemConfigs or { }) outputs);
  };

  # 每个节点由自己的 meta + host 文件生成全部出口。
  # 节点发现、名称派生、拓扑事实都在 mylib.fleet 内完成。
  mkHost = import ../lib/mkHost.nix {
    inherit
      inputs
      lib
      mylib
      mkSpecialArgs
      ;
  };

  # 按 node.system 分组；perSystem 的 checks/topology 仍然按系统取视图。
  architectureOutputs = lib.mapAttrs (
    _system: nodes:
    mergeHostOutputs (
      map (
        node:
        mkHost {
          inherit (node) name;
          inherit node;
        }
      ) nodes
    )
  ) (lib.groupBy (node: node.system) (builtins.attrValues mylib.fleet.nodes));

  unsupportedNodes = lib.filter (node: !(builtins.elem node.system supportedSystems)) (
    builtins.attrValues mylib.fleet.nodes
  );

  # perSystem 会直接取 architectureOutputs.${system}；每个 supported system 必须有节点。
  missingSystemHosts = lib.filter (
    system: !(builtins.hasAttr system architectureOutputs)
  ) supportedSystems;

  architectureOutputValues = builtins.attrValues architectureOutputs;
  currentSystem = builtins.currentSystem or null;

  # deploy-rs 的 deployChecks 只对“当前求值系统”运行。
  # why: deploy-rs 的检查实现按 system 分发，跨系统强行求值没有收益，还会引入噪音。
  currentSystemValues =
    if currentSystem != null && builtins.hasAttr currentSystem architectureOutputs then
      [ architectureOutputs.${currentSystem} ]
    else
      [ ];

  # 仅收敛当前系统的 deploy nodes，供 deployChecks 使用。
  deployCurrent = {
    nodes = lib.attrsets.mergeAttrsList (map (it: it.deploy.nodes or { }) currentSystemValues);
  };

  # flake 顶层需要汇总后的 darwin/nixos/deploy/sm-vps outputs。
  mergedNixosConfigurations = lib.attrsets.mergeAttrsList (
    map (it: it.nixosConfigurations or { }) architectureOutputValues
  );
  mergedDarwinConfigurations = lib.attrsets.mergeAttrsList (
    map (it: it.darwinConfigurations or { }) architectureOutputValues
  );
  mergedDeployNodes = lib.attrsets.mergeAttrsList (
    map (it: it.deploy.nodes or { }) architectureOutputValues
  );
  mergedHomeConfigurations = lib.attrsets.mergeAttrsList (
    map (it: it.homeConfigurations or { }) architectureOutputValues
  );
  mergedSystemConfigs = lib.attrsets.mergeAttrsList (
    map (it: it.systemConfigs or { }) architectureOutputValues
  );
in
assert lib.assertMsg (unsupportedNodes == [ ])
  "fleet: nodes declare unsupported systems: ${
    lib.concatMapStringsSep ", " (n: n.name) unsupportedNodes
  }";
assert lib.assertMsg (
  missingSystemHosts == [ ]
) "flake: supported systems have no host outputs: ${lib.concatStringsSep ", " missingSystemHosts}";
{
  systems = supportedSystems;

  perSystem =
    { system, ... }:
    let
      specialArgs = genSpecialArgs system;
      inherit (specialArgs) pkgs;
      architectureOutput = architectureOutputs.${system};
      libChecks = import ../tests {
        inherit pkgs;
        inherit (pkgs) lib;
      };

      # nix-unit suites：单测与源码同目录，统一在此装配。
      nixUnitSuites = [
        (import ../lib/fleet/host-metadata-test.nix { inherit (mylib) fleet; })
        (import ../lib/vps-sysctl-test.nix { inherit (mylib) vpsSysctl; })
        (import ../lib/hardware-profile-test.nix { inherit (mylib) hardwareProfile; })
        (import ../lib/tailscale-test.nix { inherit lib; })
        (import ../lib/mihomo/outbounds-test.nix { inherit lib; })
      ];
      nixUnitTests = builtins.foldl' (acc: suite: acc // suite) { } nixUnitSuites;
      nixUnitTestCount = builtins.foldl' (
        total: suite: total + builtins.length (builtins.attrNames suite)
      ) 0 nixUnitSuites;

      # deploy-rs 官方推荐把 deployChecks 接到 flake checks。
      # 注意：这里只在当前 system 上启用，避免无意义的跨系统检查。
      deployChecks =
        if
          currentSystem != null
          && system == currentSystem
          && builtins.hasAttr currentSystem inputs."deploy-rs".lib
        then
          inputs."deploy-rs".lib.${currentSystem}.deployChecks deployCurrent
        else
          { };

      # Host evaluation 契约检查：保证当前 system 下注册的每个
      # nixosConfigurations / darwinConfigurations 都能被完整求值。
      #
      # 为什么必须存在：
      #   `nix flake check` 默认 *不会* 触发 `nixosConfigurations.*` 的求值；
      #   它只检查 `checks.<system>.*` / `packages.<system>.*` / `apps.<system>.*`。
      #   于是像 `home.stateVersion` 未定义、`home/base` 误注释这种问题，
      #   只在 `nix run .#deploy-rs -- .#<host>` 真去 deploy 时才会爆，
      #   构成了「绿色 CI + 红色 deploy」的盲区。
      #
      # 工作机制（轻量但严格）：
      #   - `toString cfg.config.system.build.toplevel.drvPath` 触发 host
      #     的完整 module evaluation（求 .drv hash 必须 eval 所有 option）。
      #   - `toString` 同时 strip 掉 string context，导致 runCommand 看到的
      #     是字面量 path，*不会* 把 toplevel 列为 build dependency。
      #   - 结果：check 失败 ⇔ eval 失败；check pass *不* 触发 host build，
      #     成本接近 0，但能挡住 stateVersion / option collision / 缺 import
      #     等所有静态可发现的 deploy-time eval error。
      #
      # 命名约定：
      #   `host-eval-<hostname>`，便于 `nix flake check` 输出中肉眼定位。
      # 覆盖三类出口（S4 起含 sm 轨）：
      #   - nixosConfigurations / darwinConfigurations：config.system.build.toplevel.drvPath
      #   - systemConfigs（sm）：config.build.toplevel.drvPath
      #   - homeConfigurations（standalone HM）：activationPackage.drvPath
      # 注意：host-eval 只覆盖「当前求值 system」（architectureOutputs.${system}）。
      #   例如 sm-vps-tc 是 x86_64-linux，它在 Darwin 上求值 flake check 时不会生成
      #   host-eval-sm-vps-tc（只有 x86_64-linux 的 check 才会）。CI 若跑在 Darwin，
      #   sm 轨的 eval 门禁不会触发——需在 x86_64-linux 的 job 上才有意义。
      hostEvalChecks =
        let
          arch = architectureOutput;
          allHosts = (arch.nixosConfigurations or { }) // (arch.darwinConfigurations or { });
          allSystems = arch.systemConfigs or { };
          allHomes = arch.homeConfigurations or { };
          # builtins.seq 先把目标 drvPath 求值到 WHNF（这必须完整 eval 整个配置，
          # 正是契约检查的核心），再返回固定字面量。
          # Why: 若直接把 `drvPath`（带 store context）传给 runCommandLocal，会被当成
          # build input 而真的去构建整台系统（nix flake check 每次构建上万 derivations）。
          # seq 剥离 context → check 只做 eval，秒级完成；同理也不会残留 unused binding。
          mkEvalCheck =
            prefix: drvPath:
            pkgs.runCommandLocal "${prefix}" { } (builtins.seq drvPath ''echo "eval-ok" > $out'');
          mkHostEval =
            name: cfg:
            lib.nameValuePair "host-eval-${name}" (
              mkEvalCheck "host-eval-${name}" cfg.config.system.build.toplevel.drvPath
            );
          # sm systemConfigs：config.build.toplevel（与 nixos 结构一致）
          mkSystemEval =
            name: cfg:
            lib.nameValuePair "host-eval-${name}" (
              mkEvalCheck "host-eval-${name}" cfg.config.build.toplevel.drvPath
            );
          # standalone HM：顶层 activationPackage（deploy-rs activate.home-manager 期望的结构）
          mkHomeEval =
            name: cfg:
            lib.nameValuePair "hm-eval-${name}" (mkEvalCheck "hm-eval-${name}" cfg.activationPackage.drvPath);
          # github-runner 在唯一宿主上 enable=false，hostEvalChecks 不会求值其配置体；
          # 用最小 NixOS 配置强制求值 enabled 路径，避免上游 option 改名/类型变化
          # 直到首次真正启用并部署时才暴露（green CI + red deploy）。
          mkRunnerEval = lib.optionalAttrs (system == "x86_64-linux") {
            "github-runner-eval" =
              mkEvalCheck "github-runner-eval"
                (inputs.nixpkgs.lib.nixosSystem {
                  inherit system;
                  modules = [
                    inputs.sops-nix.nixosModules.sops
                    ../modules/nixos/infra/github-runner.nix
                    {
                      modules.infra.github-runner.enable = true;
                      sops = {
                        validateSopsFiles = false;
                        defaultSopsFile = ../secrets/secrets.yaml;
                        age.keyFile = "/run/age/keys.txt";
                      };
                      fileSystems."/" = {
                        device = "/dev/null";
                        fsType = "ext4";
                      };
                      boot.loader.grub.devices = [ "/dev/null" ];
                      system.stateVersion = "25.05";
                    }
                  ];
                }).config.system.build.toplevel.drvPath;
          };
        in
        (lib.mapAttrs' mkHostEval allHosts)
        // (lib.mapAttrs' mkSystemEval allSystems)
        // (lib.mapAttrs' mkHomeEval allHomes)
        // mkRunnerEval;
    in
    {
      # flake apps:
      # - deploy-rs: 统一部署入口
      # - nixos-facter: 直接暴露 fact collection CLI，便于 `nix run .#nixos-facter`
      apps = {
        deploy-rs = inputs."deploy-rs".apps.${system}.deploy-rs;
        default = inputs."deploy-rs".apps.${system}.default;
      }
      //
        lib.optionalAttrs
          (
            pkgs.stdenv.hostPlatform.isLinux
            && builtins.hasAttr "packages" inputs.nixos-facter
            && builtins.hasAttr system inputs.nixos-facter.packages
            && builtins.hasAttr "default" inputs.nixos-facter.packages.${system}
          )
          {
            nixos-facter = {
              type = "app";
              program = "${inputs.nixos-facter.packages.${system}.default}/bin/nixos-facter";
            };
          };

      # nix-android CLI: 只在 macOS controller 上暴露（手机连在 macos-ws）。
      packages = lib.optionalAttrs (system == "aarch64-darwin") {
        android-rebuild = inputs.nix-android.packages.${system}.android-rebuild;
      };

      # 注意：`checks` 是仓库默认质量闸门的统一入口。
      # deploy-rs checks 负责 deployment safety，libChecks 负责仓库内的基础回归测试，
      # hostEvalChecks 负责「flake 输出的每个 host 都能完整求值」的契约。
      checks = deployChecks // libChecks // hostEvalChecks;

      # nix-unit：lib 纯函数单测（与源码同目录的 *-test.nix），
      # 由 nix-unit 的 flake-parts module 自动生成 checks.<system>.nix-unit，挂进 `nix flake check`。
      # - `inputs`：把 flake 顶层 inputs 整组透传给 nix-unit 的运行期 re-eval。
      #   Why: nix-unit 会在其 builder 的沙箱里重新求值 `self#tests.systems.<system>`，
      #   未注入的 input 会被当作“需重新 fetch 的 flake”，而沙箱无网络 → 直接失败；
      #   注入整组 inputs 就保证只在本机已 resolve 的 store 里取，零网络依赖。
      # - `tests`：lib 纯函数/宿主不变量断言 suite（vps-sysctl、hardware-profile、fleet、tailscale、mihomo outbounds）.
      # allowNetwork：仅注入顶层 inputs 还不够 —— 本仓是大 flake，含非顶层、也
      # 不 follow nixpkgs 的间接 input（如 flake-parts 的子输入 nixpkgs-lib）。
      # check 沙箱内重求值 `self` 需要它们，却无网（CI 上 `Could not resolve host: github.com`）。
      # nix-unit 官方为“依赖 flake inputs 的测试”开的开关：使本 check 变为
      # fixed-output derivation，构建沙箱内允许联网取缺失的间接 input。
      nix-unit = {
        allowNetwork = true;
        inherit inputs;
        # nix-unit 会静默忽略不以 `test` 开头的用例；`//` 合并同名会静默覆盖。
        # 在装配处统一断言，避免“测试假绿/漏跑”。
        tests =
          assert lib.assertMsg (lib.all (name: lib.hasPrefix "test" name) (
            builtins.attrNames nixUnitTests
          )) "nix-unit: every test case name must start with 'test'";
          assert lib.assertMsg (
            builtins.length (builtins.attrNames nixUnitTests) == nixUnitTestCount
          ) "nix-unit: duplicate test case name across suites";
          nixUnitTests;
      };

      # 开发环境：CI 与本地共享同一套工具，保证 pre-commit / linter 行为一致。
      # 工具清单唯一来源是 lib/precommit-tools.nix（与 home.packages 共用，见
      # home/base/devops/default.nix），加/换 linter 只改一处。
      # 用法：CI 里 `nix develop -c pre-commit run --all-files`；本地 `nix develop` 亦可。
      devShells.default = pkgs.mkShell {
        name = "dotfiles-dev";
        packages = mylib.precommitTools { inherit pkgs; };
      };

      # infra 工具链：本地与 GitHub Actions 共用，避免 CI runner 上 ad-hoc 安装。
      # 包清单唯一来源是 lib/infra-tools.nix（与 home/base/devops/tf.nix 共用）。
      # 用法：`nix develop .#infra -c tofu version`。
      devShells.infra = pkgs.mkShell {
        name = "dotfiles-infra";
        packages = lib.concatLists (lib.attrValues (mylib.infraTools { inherit pkgs; }));
        # terranix 在运行期 `import <nixpkgs> {}`；默认 NIX_PATH 是 flake
        # registry 的 `flake:nixpkgs`（不随 flake.lock 固定）。这里指向本 flake
        # 的 nixpkgs，保证 task tf:terranix 与 CI freshness 检查用同一份 lib。
        shellHook = ''
          export NIX_PATH="nixpkgs=${pkgs.path}"
        '';
      };

      # 舰队拓扑图（README 用）：nix-topology 自动从 nixosConfigurations 提取节点，
      # 配合 topology.nix 手写的网络/外部设备，渲染成 SVG。
      topology = {
        modules = [
          # fleet registry 从 flake 层注入，避免 topology.nix 再扫描一次 hosts/**/meta.nix。
          (import ../topology.nix { inherit (mylib) fleet; })
          {
            # 注入当前 system 的 nixosConfigurations，让 nix-topology 自动提取主机接口/服务。
            inherit (architectureOutput) nixosConfigurations;
          }
        ];
      };
    };

  flake = {
    # 跨 Nix / Terraform 共享的 infra facts，见 infra/facts.nix。
    # terranix stack 直接 import 该文件；这个 flake 输出只用于调试/查看。
    infraFacts = import ../infra/facts.nix;

    # nix-android: 手机配置只由 macOS（aarch64-darwin）作为 controller 驱动。
    androidConfigurations.phone = inputs.nix-android.lib.mkDevice {
      system = "aarch64-darwin";
      modules = [ (mylib.relativeToRoot ".taskfile/nix/nix-android/phone.nix") ];
      lockFile = mylib.relativeToRoot ".taskfile/nix/nix-android/apps.lock.json";
    };

    darwinConfigurations = mergedDarwinConfigurations;
    # 部署路由事实：deploy-rs / sm / ansible-hm 三条 track 的节点列表来源。
    deployRoutes = mylib.fleet.deployRoutes;
    deploy = {
      nodes = mergedDeployNodes;
    };
    nixosConfigurations = mergedNixosConfigurations;
    # sm-vps 平行轨出口
    homeConfigurations = mergedHomeConfigurations;
    systemConfigs = mergedSystemConfigs;

    # 机读 fleet 清单（调试/外部消费）。
    # infra 的 DNS/Tailscale terranix 直接 import lib/fleet，不依赖这个输出。
    fleetMetadata = {
      derpNodes = lib.mapAttrs (_name: node: {
        publicIpv4 = node.publicIpv4 or null;
        domain = node.derper.domain;
        dnsKey = node.derper.dnsKey or null;
        dnsComment = node.derper.dnsComment or null;
      }) mylib.fleet.derperNodes;
    };
  };
}
