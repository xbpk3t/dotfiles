{ lib, ... }:
let
  # LUC-645 Phase 4: 配置实例化已移交 den（见 modules/den/instantiate.nix）。
  # 旧构造器 nixosSystem / macosSystem / homeStandalone / systemManager 已删除，
  # 这里只保留与框架无关的领域逻辑与派生视图。
  #
  # 跨机拓扑 registry（node-keyed）
  fleet = import ./fleet { inherit lib; };
  kernelTuning = import ./kernel-tuning.nix { inherit lib; };
  desktopPowerProfile = import ./desktop-power-profile.nix { inherit lib; };
  hardwareProfile = import ./hardware-profile.nix { inherit lib; };
  nixCacheSettings = import ./nix-cache-settings.nix { inherit fleet; };
  # pre-commit 依赖工具集（单一事实来源，devShell 与 home.packages 共用）
  precommitTools = import ./precommit-tools.nix;
  # infra 工具链（单一事实来源，devShells.infra 与 modules.devops.tf 共用）
  infraTools = import ./infra-tools.nix;

  # use path relative to the root of the project
  relativeToRoot = lib.path.append ../.;
  # Custom utilities
  scanPaths =
    path:
    builtins.map (f: (path + "/${f}")) (
      builtins.attrNames (
        lib.attrsets.filterAttrs (
          path: _type:
          (_type == "directory") # include directories
          || (
            (path != "default.nix") # ignore default.nix
            && (lib.strings.hasSuffix ".nix" path) # include .nix files
          )
        ) (builtins.readDir path)
      )
    );
in
{
  inherit
    fleet
    kernelTuning
    desktopPowerProfile
    hardwareProfile
    nixCacheSettings
    precommitTools
    infraTools
    scanPaths
    relativeToRoot
    ;
}
