# Fleet registry: derived cross-host views over the nodes discovered by nodes.nix.
#
# Node discovery (hosts/**/meta.nix -> node attrset) lives in ./nodes.nix, which
# is the single place that walks the tree. This file only derives fleet-wide
# views from that node set:
#   - nodes / tailnetNodes：按节点名索引的扁平表
#   - singboxServers：所有发布 singbox 能力的节点
#   - nezha：唯一的 hub 及其派生地址
#   - deployRsNode / deploySmHmNode：deploy-rs 节点构造器
#   - deployRoutes：按 deploy driver（deploy-rs / ansible-hm）路由的部署目标
#   - checks：可在 nix-unit 里逐条断言的不变量
#
# 单机身份/配置不要加到这里；它们属于 hosts/<name>/。
{ lib }:
let
  inherit (import ./nodes.nix { inherit lib; }) nodes allNodes hasHome;
  # Single source for the fleet's human user (lib/globals.nix).
  primaryUser = (import ../globals.nix).identity.user.username;

  # 按优先级挑一个“主机地址”作为部署/连接默认值。
  # tailnet 优先：sshd 统一经 tailnet 访问，公网 IP 只保留给 DNS/代理等对外服务。
  primaryHostForNode = name: node: node.tailscale.ip or node.ssh.host or name;

  # comments 是人工维护的运维元数据；缺失时按最保守的默认值处理。
  # 注意：`maybe submodule` 的缺省值是 null，不能只用 `or {}`（属性存在但值为
  # null 时 `or` 不会兜底），否则未来漏写 hosting 会变成 eval 错误而不是 check 报红。
  commentsOf =
    node:
    let
      c = node.comments or null;
    in
    if c == null then { } else c;
  hostingOf =
    node:
    let
      h = (commentsOf node).hosting or null;
    in
    if h == null then { } else h;
  lifecycleOf = node: (commentsOf node).lifecycle or "active";

  # retired 节点不再参与部署；lifecycle 缺省视为 active。
  # 这是强语义：retired 的机器只保留配置留档，deploy 入口不应再看到它。
  isRetired = node: lifecycleOf node == "retired";

  # 可远程部署的节点：driver 由 nodes.nix 派生。这里只发布部署路由消费的最小事实，
  # hosts.nu / Ansible inventory 按 driver/kind 消费；自动部署由 comin（pull 模式）
  # 执行，手动部署走 deploy-rs；不把部署逻辑写进 Nix。
  deployableNodes = lib.filterAttrs (
    _: node: node.deployDriver != null && !(isRetired node)
  ) allNodes;

  defaultDeploySshUser =
    node: if node.kind == "darwin" || node.kind == "sm" then primaryUser else "root";

  # SSH opts 必须与 deploy-rs 完全一致：deployTarget 与 deployRoutes 共用这一份推导。
  # 不要在 deployRoutes 里另写一份，否则 pre-check/post-processing 会和 deploy-rs 漂移。
  sshOptsFor =
    node: defaultSshPort:
    let
      ssh = node.ssh or { };
      sshPort = ssh.port or defaultSshPort;
    in
    (ssh.opts or [ ])
    ++ lib.optionals (sshPort != null) [
      "-p"
      (toString sshPort)
    ];

  deployRoutes = lib.mapAttrs (name: node: {
    driver = node.deployDriver;
    inherit (node) kind;
    host = node.ssh.host or (primaryHostForNode name node);
    sshUser = node.ssh.user or (defaultDeploySshUser node);
    port = node.ssh.port or null;
    # Keep pre-check/post-processing SSH aligned with deploy-rs.
    sshOpts = sshOptsFor node null;
    # 无人值守部署策略：默认 false，必须由 host meta 显式 opt-in。
    # 不能用 deployDriver 推断：可远程部署 ≠ 可自动部署（USB/工作站/PA 都要排除）。
    auto = (node.deploy or { }).auto or false;
    lifecycle = lifecycleOf node;
    inherit (node) system;
  }) deployableNodes;

  tailnetNodes = lib.filterAttrs (_: node: node ? tailscale && node.tailscale ? ip) allNodes;

  # DERP 节点必须声明非空 domain/dnsKey 和 publicIpv4；否则 ACME/DNS 会漂移。
  derperNodeComplete =
    node:
    (node.derper.domain or "") != ""
    && (node.derper.dnsKey or "") != ""
    && (node.publicIpv4 or null) != null;

  # 发布给 TF DNS 的 DERP 节点视图。这里不静默过滤不完整节点：
  # 生成物漏掉一条记录会让 Terraform 删除已有 DNS record；直接 throw 更安全。
  derperNodes = lib.mapAttrs (
    name: node:
    if derperNodeComplete node then
      node
    else
      throw "fleet: incomplete derper meta for '${name}' (need derper.domain, derper.dnsKey, publicIpv4)"
  ) (lib.filterAttrs (_: node: node ? derper) allNodes);

  # 发布给 client 的 singbox server 视图：补 hostName 和 server。
  # server 解析顺序：显式 meta → publicIpv4 → tailnet/ssh 地址。
  singboxServers = lib.filter (s: s != null) (
    lib.attrsets.mapAttrsToList (
      name: node:
      if node ? singbox then
        node.singbox
        // {
          hostName = node.hostName or name;
          server = node.singbox.server or (node.publicIpv4 or (primaryHostForNode name node));
        }
      else
        null
    ) allNodes
  );

  # Nezha: exactly one node may declare `nezha.hub = true`. Agents derive
  # their dashboard address from that node, so the hub address stays in the
  # fleet registry instead of being duplicated in host modules.
  nezhaHub =
    let
      hubs = lib.filter (node: node.nezha.hub or false) (lib.attrValues allNodes);
    in
    if hubs == [ ] then
      null
    else if lib.length hubs > 1 then
      throw "fleet: multiple nodes declare nezha.hub = true"
    else
      builtins.head hubs;

  # Hub 端口的默认值只在这里维护；host 模块和 Nezha 模块都从这里取。
  nezhaDefaultPort = 8008;

  nezhaServer =
    if nezhaHub == null then
      throw "fleet: no node declares nezha.hub = true"
    else
      "${primaryHostForNode nezhaHub.hostName nezhaHub}:${
        toString (nezhaHub.nezha.port or nezhaDefaultPort)
      }";

  nodeList = lib.attrValues allNodes;
  every = pred: lib.all pred nodeList;

  # 不变量：值全部是布尔，nix-unit 直接消费；键以 test- 开头。
  # 注意：hostName 由 nodes.nix 从路径派生（并在 meta 自带 hostName 时直接报错），
  # 不再单列 "hostName == node key" 测试——那是构造保证的，写出来只会是永远为真的假测试。
  # 同理，deployDriver 合法性 / home 不得走 deploy-rs 已由 nodes.nix 的 assert 保证，
  # 不再重复成永远为真的 nix-unit case。
  checks = {
    # NOTE: 这里只放「schema/断言拦不住」的不变量。
    # den 的 strict 只做名字级校验（未声明字段会报错），**不做类型校验**，
    # 所以硬件完整性、deploy.auto 是否 bool、嵌套字段白名单等仍必须留在这里。
    #
    # `kind` 的「存在」已被 nodes.nix 的 kindKnown 断言覆盖（未知 kind 直接报错），
    # 不再单列 test-kind-present。
    "test-system-present" = every (node: node ? system);

    "test-stateVersion-non-empty" = every (node: (node.stateVersion or "") != "");

    "test-tailnet-ip-unique" =
      let
        ips = lib.map (node: node.tailscale.ip) (lib.attrValues tailnetNodes);
      in
      lib.length ips == lib.length (lib.unique ips);

    # DERP 节点必须声明非空 domain/dnsKey 和 publicIpv4；
    # 否则 derperNodes 会直接 throw，这个 check 让 nix-unit 也能提前报红。
    "test-derper-node-complete" = every (node: !(node ? derper) || derperNodeComplete node);

    "test-derper-domain-unique" =
      let
        domains = map (node: node.derper.domain) (
          lib.filter (node: node ? derper && node.derper ? domain) nodeList
        );
      in
      lib.length domains == lib.length (lib.unique domains);

    # dnsKey 是 Terraform records 的 for_each key；重复会静默覆盖其中一条。
    "test-derper-dns-key-unique" =
      let
        keys = map (node: node.derper.dnsKey) (
          lib.filter (node: node ? derper && node.derper ? dnsKey) nodeList
        );
      in
      lib.length keys == lib.length (lib.unique keys);

    "test-nezha-hub-at-most-one" =
      lib.length (lib.filter (node: node.nezha.hub or false) nodeList) <= 1;

    # sing-box 节点必须能从公网被 client 访问：显式 server 或 publicIpv4。
    # singboxServers 的 tailnet fallback 只作为兜底，不作为公网代理的部署方式。
    "test-singbox-server-address" = every (
      node: !(node ? singbox) || node.singbox ? server || node ? publicIpv4
    );

    # 每个节点必须有可寻址的 tailscale.ip 或 ssh.host，避免 primaryHostForNode 回退到节点名。
    "test-node-addressable" = every (
      node: (node.tailscale.ip or null) != null || (node.ssh.host or null) != null
    );

    "test-deploy-route-host" = lib.all (route: route.host != "") (lib.attrValues deployRoutes);

    # `deploy.auto` 是「该节点参与自动部署」的**唯一声明点**：它直接决定
    # `modules.infra.comin.enable`（见 modules/nixos/infra/comin.nix），
    # 所以声明与行为不会再脱钩。
    #
    # 下面两条是这条契约的机械保证。为什么必须放在 fleet 而不是 schema：
    # den 的 strict 只做名字级校验，schema 里声明的 option 类型**不生效**
    # （实测 `deploy.auto = "notabool"` 会被接受，见 modules/den/schema.nix）。
    # 所以类型与 kind 对齐都在这里兜底。
    #
    # 1) 必须是 bool —— 否则 `comin.enable` 会拿到一个非 bool，报错点离声明处很远。
    "test-deploy-auto-bool" = every (node: builtins.isBool ((node.deploy or { }).auto or false));

    # 2) `auto = true` 只允许 NixOS：comin 只在 NixOS 上跑（sm/hm/darwin 走
    #    ansible / deploy-rs 的手动路径）。给它们写 true 不是「暂时没启用」，
    #    而是声明了一个不存在的能力——直接让 test 失败，别等线上发现。
    #
    # `isBool` 短路不是为了容错，而是为了把非 bool 的报错留给上面那条：
    # 直接写 `!auto` 会让类型错误在这里炸成求值崩溃（`!` 要求 bool），
    # 失败信息指向 `!` 而不是「你写错了类型」。
    "test-deploy-auto-only-nixos" = every (
      node:
      let
        a = (node.deploy or { }).auto or false;
      in
      !(builtins.isBool a && a) || node.kind == "nixos"
    );

    # comments 是人工维护的声明字段。den strict 只校验字段名、
    # 不校验类型（见 modules/den/schema.nix），所以类型与一致性在这里兜底。
    "test-comments-present" = every (node: node ? comments);

    "test-lifecycle-valid" = every (
      node:
      builtins.elem (lifecycleOf node) [
        "active"
        "staging"
        "retired"
      ]
    );

    "test-online-type" = every (
      node:
      let
        online = (commentsOf node).online or null;
      in
      online == null || builtins.isBool online
    );

    # online 是人工快照；要求显式声明，避免新 host 漏写后 agent 只能猜。
    "test-online-present" = every (node: (commentsOf node) ? online);

    # retired 是“不再运维”的强声明，不能同时宣称在线。
    "test-retired-offline" = every (
      node: lifecycleOf node != "retired" || ((commentsOf node).online or null) != true
    );

    "test-owner-type" = every (
      node:
      let
        owner = (commentsOf node).owner or null;
      in
      owner == null || builtins.isString owner
    );

    "test-form-valid" = every (
      node:
      builtins.elem (hostingOf node).form [
        "physical"
        "vm"
        "pa"
      ]
    );

    "test-provider-type" = every (
      node:
      let
        v = (hostingOf node).provider or null;
      in
      v == null || builtins.isString v
    );

    # billing 只对 vm/pa 且由自己付费的机器出现；且必须有 provider。
    "test-billing-form" = every (
      node:
      let
        c = commentsOf node;
      in
      !(c ? billing)
      || builtins.elem (hostingOf node).form [
        "vm"
        "pa"
      ]
    );

    "test-billing-provider" = every (
      node:
      let
        c = commentsOf node;
      in
      !(c ? billing) || ((hostingOf node).provider or null) != null
    );

    "test-billing-end-date-format" = every (
      node:
      let
        b = (commentsOf node).billing or null;
      in
      b == null
      || (b.endDate or null) == null
      || builtins.match "[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]" b.endDate != null
    );

    "test-billing-auto-renew-type" = every (
      node:
      let
        b = (commentsOf node).billing or null;
      in
      b == null || (b.autoRenew or null) == null || builtins.isBool (b.autoRenew or null)
    );

    "test-notes-type" = every (
      node:
      let
        v = (commentsOf node).notes or null;
      in
      v == null || builtins.isString v
    );

    # SSH 登录用户只由 ssh.user 决定；deploy.sshUser 不是有效契约。
    "test-no-deploy-ssh-user" = every (node: (node.deploy.sshUser or null) == null);

    # 用户身份是 flake globals.identity，不允许回流到 per-node meta。
    "test-no-per-node-identity" = every (node: !(node ? user) && !(node ? time) && !(node ? editor));

    # 硬件事实只放 hostMeta.hardware；mode/profile 是策略，不进 meta。
    "test-hardware-facts-only" = every (
      node:
      let
        hardware = node.hardware or { };
      in
      !(hardware ? mode) && !(hardware ? profile)
    );

    # 一旦声明 hardware，就必须提供完整事实，避免 mkSysctl 缺参。
    "test-hardware-complete" = every (
      node:
      let
        hardware = node.hardware or null;
      in
      hardware == null
      || (hardware ? cpuCores && hardware ? memGiB && hardware ? bwMbps && hardware ? rttMs)
    );
  };

  # 所有 deploy-rs 节点共享的 SSH 目标解析（hostname / sshUser / sshOpts）。
  # NixOS / darwin / sm 的差异只在 profiles 与 rollback 策略，留在各构造器里。
  deployTarget =
    {
      name,
      node,
      defaultSshUser,
      remoteBuild ? true,
    }:
    let
      ssh = node.ssh or { };
    in
    {
      # What：部署目标地址（IP/域名/别名）。
      # Why：由 fleet registry 的 ssh.host/tailscale.ip 统一推导，避免重复填部署字段。
      hostname = ssh.host or (primaryHostForNode name node);
      # What：SSH 用户名。
      # Why：默认值由平台构造器给出，允许每个节点覆盖（node.ssh.user）。
      sshUser = ssh.user or defaultSshUser;
      # What：额外 SSH 参数（如端口）。
      # Why：deploy-rs 没有独立的 sshPort 字段，只能通过 sshOpts 传递。
      sshOpts = sshOptsFor node null;
      # What：是否在远端构建。
      # Why：与 Colmena 的 buildOnTarget 行为一致，避免本地负载。
      inherit remoteBuild;
    };

  deployRsNode =
    {
      name,
      node,
      nixosConfiguration,
      deployLib,
      defaultSshUser ? "root",
      remoteBuild ? true,
    }:
    deployTarget {
      inherit
        name
        node
        defaultSshUser
        remoteBuild
        ;
    }
    // {
      profiles.system = {
        # What：远端激活该 profile 的用户。
        # Why：NixOS 系统级激活必须以 root 执行。
        user = "root";
        # What：NixOS 系统 profile 的激活路径（系统 closure）。
        # Why：deploy-rs 通过 deployLib.activate.nixos 生成可执行的激活入口。
        path = deployLib.activate.nixos nixosConfiguration;
      };
    };

  # sm-vps 平行轨（非 NixOS）的 deploy-rs 节点构造。
  # 与 deployRsNode 的区别：
  #   - 两个 profile：`system`（system-manager）与 `home`（standalone HM）
  #   - `system` 用 activate.custom 包 system-manager-engine 的 activate（需 root → user = "root"）
  #   - `home` 用 activate.home-manager（以 SSH 用户激活用户 profile）
  #   - 默认 remoteBuild = true（与 deployRsNode 对齐：在目标机构建，Mac 零闭包下载。
  #     对抗验证：deploy-rs remote_build 用 nix copy -s --derivation + nix build --store ssh-ng://，
  #     本地 store 仅增量 eval 产物。R3 旧决策（false）是为容器跳板时代，真机应走 remote_build。）
  # 设计约束（与主航道隔离）：
  #   - 不修改 deployRsNode 的 activate.nixos 语义
  #   - system profile 的 user 固定为 root（sm 激活写 /etc、systemd、/var/lib）
  #     → deploy-rs 在 sshUser != root 时自动用 `sudo <user>` 包装（容器内 luck 有 NOPASSWD sudo）
  #   - profilesOrder 固定先 system 后 home（先建系统态再收敛用户态）
  deploySmHmNode =
    {
      name,
      node,
      # system-manager toplevel（config.build.toplevel）
      systemToplevel,
      # standalone HM 的 activationPackage（homeConfigurations.<name>.activationPackage）
      homeActivationPackage,
      deployLib,
      defaultSshUser ? primaryUser,
      remoteBuild ? true,
    }:
    let
      # sm 引擎激活：deploy-rs 先 nix-env --set 把 $PROFILE 指向 toplevel，
      # 再运行 activate 脚本；引擎读 $PROFILE 下的 etc/services 描述并落地。
      # 关键坑（Phase 8 实测）：
      # 1. --store-path 是 activate 子命令的参数（sm 1.1.0 语法），不是顶层参数。
      # 2. $PROFILE 是 /nix/var/nix/profiles/system 的 symlink 链（system -> system-1-link ->
      #    /nix/store/...），sm 引擎 TryFrom<PathBuf> 遇到「相对 symlink 目标」会报
      #    "not in nix store: system-1-link"。必须 readlink -f 解析到真实 store 路径。
      # 引擎本身不依赖 nix 命令（activate 只跑 preActivationAssertions + 应用状态）。
      smActivate = "REAL=\$(readlink -f \$PROFILE) && \$PROFILE/bin/system-manager-engine activate --store-path \$REAL";

      target = deployTarget {
        inherit
          name
          node
          defaultSshUser
          remoteBuild
          ;
      };
    in
    target
    // {
      # magic rollback：deploy-rs 0.1.0 的 canary 确认机制有确认竞态 bug——
      # home-manager 激活成功（远端已删 canary）后确认命令再删一次会失败并整节点
      # 回滚（实测：Activation succeeded → rm canary No such file → 误回滚）。
      # 关闭它：sm 激活失败本来就是报错（不静默半挂），home 激活幂等可重试；
      # 相比"激活成功被误回滚"，"失败不自动回滚"的代价更小（留手动重试）。
      # 若未来 deploy-rs 修了 canary 竞态，可考虑重开（deploy-rs confirmTimeout 单位=秒）。
      magicRollback = false;
      confirmTimeout = 600;
      profiles = {
        # 系统轨：sm 激活必须 root（写 /etc、systemd、/var/lib/system-manager）。
        system = {
          user = "root";
          path = deployLib.activate.custom systemToplevel smActivate;
        };
        # 用户轨：standalone HM 以 SSH 用户（luck）激活用户 profile。
        home = {
          user = target.sshUser;
          path = deployLib.activate.home-manager homeActivationPackage;
        };
      };
      profilesOrder = [
        "system"
        "home"
      ];
    };
in
{
  inherit
    deployTarget
    primaryHostForNode
    tailnetNodes
    derperNodes
    singboxServers
    deployRsNode
    deploySmHmNode
    deployRoutes
    deployableNodes
    checks
    ;

  # 扁平化所有 group 的节点（节点名全局唯一，可直接查找）。
  inherit nodes;

  # Whether a node carries a home.nix (single definition, see nodes.nix).
  inherit hasHome;

  nezha = {
    hub = nezhaHub;
    server = nezhaServer;
    defaultPort = nezhaDefaultPort;
  };
}
