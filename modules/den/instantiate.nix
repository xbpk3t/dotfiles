# den host/home instantiation for the legacy host modules.
#
# Phase 1-2 goal (LUC-645): let den produce configurations from the SAME host
# modules the legacy pipeline uses, so the two can be compared drv-for-drv
# before the legacy path is deleted.
#
# The legacy pipeline (lib/nixos.nix, lib/macos.nix, lib/home-standalone.nix)
# does three things den does not do by default:
#   1. specialArgs  = { inputs, mylib, globals, hostMeta, userMeta, ... }
#   2. pkgs         = per-host channel (rolling / stable), NOT the default set
#   3. extra modules = nix-topology, home-manager wiring, nix-index-database, sops
#
# `den.schema.host.instantiate` / `den.schema.home.instantiate` are the
# supported override points for exactly this, so nothing is re-implemented:
# we call the same builders with the same arguments.
{
  inputs,
  lib,
  ...
}:
let
  mylib = import ../../lib { inherit lib; };

  # The RAW meta.nix attrset per node.
  #
  # Making every meta field a real den option (modules/den/schema.nix) turns
  # "absent" into "null", and existing consumers rely on absence semantics
  # (`hostMeta.derping.domain or ""`, `hostMeta.singbox or { }`, ...). Feeding
  # the option-backed entity into specialArgs changed those values (measured:
  # nezha.port became null and broke a `port`-typed option; home.username
  # became null; hm-lightvela's home-manager-files changed).
  # So the schema VALIDATES the host entity, while specialArgs keeps reading the
  # original attrset — same values as before strict mode.
  inherit (import ../../lib/fleet/nodes.nix { inherit lib; }) nodes;
  rawNode = host: nodes.${host.name} or host;
  # globals is a typed den.schema.conf option (modules/den/globals.nix); the
  # plain values live in lib/globals.nix so specialArgs and perSystem share one
  # source without reading flake-parts config.
  globals = import ../../lib/globals.nix;

  specialArgsLib = import ../../lib/special-args.nix {
    inherit
      inputs
      globals
      ;
  };
  inherit (specialArgsLib) mkSpecialArgs;

  # Shared extra modules for every NixOS host, mirroring lib/nixos.nix.
  nixosExtraModules = [
    inputs.nix-topology.nixosModules.topology
  ];

  homeExtraModules = [
    inputs.nix-index-database.homeModules.default
    inputs.sops-nix.homeManagerModules.sops
  ];

  # Home Manager wired the same way lib/nixos.nix does it (useGlobalPkgs so the
  # home reuses the host's package set, which is what makes the per-host channel
  # switch apply to HM as well).
  #
  # `users.<name>.imports` is what actually registers a home: without it
  # `home-manager.users` stays empty and `users.<name>.packages` gets no
  # home-manager-path.
  #
  # Imports are PER USER (host.__userHomeImports, built by modules/den/hosts.nix):
  # the primary user follows the host's home.nix chain, additional users follow
  # the `home/<user>/default.nix` convention. Giving every user the primary's
  # imports would silently clone one profile onto all accounts.
  mkHomeManagerModule =
    host:
    let
      specialArgs = mkSpecialArgs host.system mylib (rawNode host);
      userImports = host.__userHomeImports or { };
    in
    {
      home-manager = {
        useGlobalPkgs = true;
        useUserPackages = true;
        backupFileExtension = null;
        extraSpecialArgs = specialArgs;
        users = lib.genAttrs (lib.attrNames host.users) (user: {
          imports = (userImports.${user} or [ ]) ++ homeExtraModules;
        });
      };
    };
in
{
  den.schema.host =
    {
      config,
      ...
    }:
    {
      # den gives us { modules }, where modules already contains the resolved
      # aspect tree (the host's `nixos` class). We only add what den leaves to
      # the caller: specialArgs, pkgs, and the shared extra modules.
      instantiate =
        { modules, ... }:
        let
          host = config;
          specialArgs = mkSpecialArgs host.system mylib (rawNode host);
        in
        if host.class == "nixos" then
          inputs.nixpkgs.lib.nixosSystem {
            inherit (host) system;
            inherit (specialArgs) pkgs;
            specialArgs = builtins.removeAttrs specialArgs [ "pkgs" ];
            modules =
              modules
              ++ nixosExtraModules
              ++ lib.optionals (host.__userHomeImports or { } != { }) [
                inputs.home-manager.nixosModules.home-manager
                (mkHomeManagerModule host)
              ];
          }
        else if host.class == "darwin" then
          # Mirror lib/macos.nix exactly: pkgs stays INSIDE specialArgs (no
          # top-level `pkgs` argument to darwinSystem) and is re-exported via
          # `nixpkgs.pkgs`. Passing it as a top-level arg instead changes the
          # resulting system-path (terminfo) and drifts from the legacy path.
          inputs.darwin.lib.darwinSystem {
            inherit (host) system;
            inherit specialArgs;
            modules =
              modules
              ++ [
                (_: {
                  # what: 让系统与 Home Manager 复用同一个预配置 pkgs 实例。
                  # why: 使用 home-manager.useGlobalPkgs 时，设置 nixpkgs.config/overlays 会触发警告；
                  #      通过 nixpkgs.pkgs 复用 specialArgs.pkgs 可避免该问题并保持一致性。
                  nixpkgs.pkgs = specialArgs.pkgs;
                })
              ]
              ++ lib.optionals (host.__userHomeImports or { } != { }) [
                inputs.home-manager.darwinModules.home-manager
                (mkHomeManagerModule host)
              ];
          }
        else if host.class == "systemManager" then
          inputs.system-manager.lib.makeSystemConfig {
            # sm 走 specialArgs（新 API 用 specialArgs，extraSpecialArgs 已 deprecated）。
            # 旧路径 lib/mkHost.nix 传的是 `specialArgs // { inherit lib; }`，
            # 这里必须保留 per-host pkgs：modules/sm/mihomo.nix 等消费
            # customPkgsOverlay（with_gvisor / with_vless），去掉后会退回
            # system-manager 的裸 nixpkgs，drv 与旧路径不一致。
            specialArgs = specialArgs // {
              inherit lib;
            };
            modules = modules ++ [
              {
                nixpkgs.hostPlatform = host.system;
                system-manager.allowAnyDistro = lib.mkDefault true;
              }
            ];
            # system-manager main 目前只声明支持 nixpkgs 26.11，仓库已到 27.05，
            # 且 upstream 尚未切 release-27.05；先显式 bypass，分支出现后移除。
            # （与 lib/system-manager.nix 保持一致）
            allowUnsupportedNixpkgs = true;
          }
        else
          throw "den: unsupported host class '${host.class}'";
    };

  # Standalone homes (den.homes) must mirror lib/home-standalone.nix:
  #   - pkgs comes from the HOME entity (den passes it in mkArgs)
  #   - extraSpecialArgs carries the same fleet context the legacy path injects
  # Without extraSpecialArgs, modules reading mylib/hostMeta loop inside
  # home-manager's own option checks (observed: infinite recursion at
  # home-manager/modules/default.nix).
  den.schema.home =
    {
      config,
      ...
    }:
    {
      # den defaults a home's pkgs to `inputs.nixpkgs.legacyPackages.<system>`,
      # which has NO custom overlays. The legacy path uses mkPkgsForHost
      # (customPkgsOverlay + mcp-servers-nix + wowtype), and modules such as
      # home/base/AI read `pkgs.voltagent-subagents` from it.
      pkgs = lib.mkDefault (specialArgsLib.mkPkgsForHost config.system (rawNode config));

      instantiate =
        { pkgs, modules, ... }:
        inputs.home-manager.lib.homeManagerConfiguration {
          inherit pkgs;
          extraSpecialArgs = builtins.removeAttrs (mkSpecialArgs config.system mylib (rawNode config)) [
            "pkgs"
          ];
          modules = modules ++ homeExtraModules;
        };
    };
}
