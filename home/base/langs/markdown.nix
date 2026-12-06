{
  pkgs,
  lib,
  config,
  ...
}:
let
  cfg = config.modules.langs.markdown;
in
{
  options.modules.langs.markdown.enable =
    lib.mkEnableOption "Markdown tools (mdq / rumdl)";

  config.home = lib.mkIf cfg.enable {
    packages = with pkgs; [
      # python313Packages.markitdown
      # docling
      mdq

      # markdownlint-cli 换 rumdl（2026-12）：仓库规则集已迁到
      # .github/linters/.rumdl.toml，装 markdownlint 会得到一套不同的默认规则。
      rumdl
      # doxx
    ];
  };
}
