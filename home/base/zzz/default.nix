{
  mylib,
  config,
  lib,
  ...
}:
let
  cfg = config.modules.zzz;
in
{
  options.modules.zzz.enable = lib.mkEnableOption "misc tools (docs API env vars)";

  imports = mylib.scanPaths ./.;

  config = lib.mkIf cfg.enable {
    # NOTE(size-gate): rendercv 已 deny（独占 220 MiB，一次性简历生成）。
    # 需要时 `nix run nixpkgs#rendercv` 就够，不必常驻。
    # 原位置：https://docs.rendercv.com/

    # For docs-alfred data-cli enrich Movie/TV/books/...
    home.sessionVariables = {
      GOOGLE_CLOUD_API_KEY = "$(cat ${config.sops.secrets.GOOGLE_CLOUD_API_KEY.path})";
      TMDB_API_KEY = "$(cat ${config.sops.secrets.API_TMDB.path})";
    };
  };

  #programs.gallery-dl = {
  #enable = true;
  #settings = {
  #  extractor.base-directory = "./";
  #  extractor.directory = ["{manga}" "{manga} c{chapter} - {title}"];
  #  extractor.mangadex = {
  #        lang = ["fa" "en"];
  #        postprocessors = {
  #    "name" = "zip";
  #    "compression" = "lzma";
  #    "extension" = "cbz";
  #};
}
