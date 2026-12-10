{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.modules.devops.cf;
in
{
  options.modules.devops.cf.enable =
    lib.mkEnableOption "Cloudflare CLI + standard env (CLOUDFLARE_* / R2 S3 credentials)";

  config = lib.mkIf cfg.enable {
    # zsh-completions also ships a Cloud Foundry `_cf`; hiPrio lets cf's own
    # zsh completion win the buildEnv collision instead of dropping it.
    home.packages = [ (lib.hiPrio pkgs.cf) ];

    home.sessionVariables = {
      # Cloudflare CLI / Terraform / provider 统一使用的标准变量名。
      CLOUDFLARE_ACCOUNT_ID = "$(cat ${config.sops.secrets.CF_ACCOUNT.path})";
      CLOUDFLARE_ZONE_ID = "$(cat ${config.sops.secrets.CF_ZONE.path})";
      CLOUDFLARE_API_TOKEN = "$(cat ${config.sops.secrets.CLOUDFLARE_API_TOKEN.path})";

      # R2 的 S3 兼容凭据；Taskfile 在调用 Terraform backend / rclone 时再映射到 AWS_*。
      R2_ACCESS_KEY_ID = "$(cat ${config.sops.secrets.CF_R2_AK.path})";
      R2_SECRET_ACCESS_KEY = "$(cat ${config.sops.secrets.CF_R2_SK.path})";
      R2_ENDPOINT_URL = "https://$(cat ${config.sops.secrets.CF_ACCOUNT.path}).r2.cloudflarestorage.com";

      # cf 的匿名遥测默认开启，与仓库其它工具保持一致关掉。
      CF_SEND_TELEMETRY = "false";
    };
  };
}
