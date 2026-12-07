{
  mylib,
  pkgs,
  lib,
  config,
  ...
}:
let
  cfg = config.modules.langs.basePackages;
in
{
  # 分组开关：默认全开，保持其他 host 的现状；小配额 host 可按组裁剪。
  options.modules.langs.basePackages = {
    enable = lib.mkEnableOption "base language toolchain (gcc / cmake / lua / miller)";

    c.enable = lib.mkEnableOption "C/C++ toolchain (gcc / cmake)" // {
      default = true;
    };

    lua.enable = lib.mkEnableOption "Lua (lua / stylua)" // {
      default = true;
    };

    miller.enable = lib.mkEnableOption "miller (mlr)" // {
      default = true;
    };
  };

  imports = mylib.scanPaths ./.;

  config.home.packages = lib.optionals cfg.enable (
    lib.optionals cfg.c.enable [
      pkgs.gcc
      pkgs.cmake
    ]
    ++ lib.optionals cfg.lua.enable [
      pkgs.lua
      # stylua 由 treefmt 安装（treefmt.toml 声明了它），不再挂在 lua 组下：
      # 否则关掉 basePackages 时 stylua 会随 lua 组消失，而 treefmt 仍引用它。
    ]
    ++ lib.optionals cfg.miller.enable [
      pkgs.miller
    ]
  );
}
