{
  pkgs,
  lib,
  config,
  ...
}:
let
  cfg = config.modules.infra.android;
in
{
  options.modules.infra.android.enable = lib.mkEnableOption "Android tools (android-tools / scrcpy)";

  config.home.packages = lib.optionals cfg.enable (
    with pkgs;
    [
      android-tools
      scrcpy
    ]
  );
}
