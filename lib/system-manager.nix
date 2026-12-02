{
  inputs,
  system-modules ? [ ],
  # system-manager 新 API 用 specialArgs；extraSpecialArgs 已 deprecated。
  specialArgs ? { },
  overlays ? [ ],
  ...
}:
inputs.system-manager.lib.makeSystemConfig {
  modules = system-modules;
  inherit overlays specialArgs;
  # system-manager main 目前只声明支持 nixpkgs 26.11，仓库已到 27.05，
  # 且 upstream 尚未切 release-27.05；先显式 bypass，分支出现后移除。
  allowUnsupportedNixpkgs = true;
}
