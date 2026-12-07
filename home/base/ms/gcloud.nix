# Google Cloud SDK。
#
# 口径（CHANGES-TODO T21）：单账号、不用 GKE，所以刻意做得比上游薄：
#   - components 默认空，不预装 gke-gcloud-auth-plugin
#   - 不提供 gcloud-change / gcloud-login 这类多账号切换脚本
#   - enable 默认 false，只在 desktop / homelab 打开
#
# 需要 GKE 认证插件时，在 host 里覆盖 components 即可，不用改本文件。
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.modules.ms.gcloud;

  # withExtraComponents 会递归解析组件依赖；传空列表时等价于基础版 SDK
  # （它内部还会自动带上 alpha / beta）。走同一个构造路径，以后加插件
  # 不用改结构。
  # 组件名写错时会在求值阶段直接报 undefined attribute，不会静默忽略。
  gcloud = pkgs.google-cloud-sdk.withExtraComponents (
    map (name: pkgs.google-cloud-sdk.components.${name}) cfg.components
  );
in
{
  options.modules.ms.gcloud = {
    enable = lib.mkEnableOption "Google Cloud SDK (gcloud / gsutil)";

    components = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = ''
        Extra google-cloud-sdk components to install, by name.

        Empty by default: single-account, non-GKE usage only needs the base
        SDK (which already bundles alpha/beta/core/gsutil). Add
        "gke-gcloud-auth-plugin" if kubectl ever needs to reach GKE.
      '';
      example = [ "gke-gcloud-auth-plugin" ];
    };
  };

  config = lib.mkIf cfg.enable {
    home.packages = [ gcloud ];
  };
}
