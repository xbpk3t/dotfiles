# Shared pkgs construction + specialArgs assembly.
#
# Extracted from outputs/default.nix so both pipelines build the SAME specialArgs
# while den and the legacy path coexist (LUC-645 Phase 1-2). Without this, den
# would have to duplicate globals/mylib/pkgs wiring and drift from the legacy
# path — the exact failure mode this refactor is meant to remove.
#
# Consumers:
#   - outputs/default.nix        (legacy: flake-parts perSystem + mkHost)
#   - modules/den/hosts.nix      (den: host instantiate)
{
  inputs,
  globals,
}:
let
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
      # schema 把未设置的 nixpkgsChannel 变成 null（不是缺失），所以不能只用
      # `or "rolling"`，否则 null 会漏进 hasAttr。
      channel =
        let
          c = hostMeta.nixpkgsChannel or null;
        in
        if c == null then "rolling" else c;
      hostName = hostMeta.hostName or hostMeta.name or "unknown";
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
  genSpecialArgs = system: mylib: {
    inherit inputs mylib globals;
    pkgs = mkPkgs system;
  };

  # host-aware specialArgs：在基础 specialArgs 之上补齐当前主机的身份信息。
  # why: user/time/networking 等主机差异数据不应散落在各模块里手写。
  mkSpecialArgs =
    system: mylib: hostMeta:
    (genSpecialArgs system mylib)
    // {
      inherit hostMeta;
      userMeta = globals.identity.user;
      mail = globals.identity.user.mail or null;
      timeMeta = globals.identity.time;
      editorMeta = globals.identity.editor;
      stateVersion = hostMeta.stateVersion or "24.11";
      pkgs = mkPkgsForHost system hostMeta;
    };
in
{
  inherit
    customPkgsOverlay
    mkPkgs
    mkPkgsFrom
    mkPkgsForHost
    genSpecialArgs
    mkSpecialArgs
    ;
}
