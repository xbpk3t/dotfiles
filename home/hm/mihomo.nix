# hm-only PA 的 mihomo client（TUN 透明代理）。
#
# PA 没有系统层控制权，用 Home Manager 的 user service 承载（root + user@0 +
# linger，见 hosts/_base/hm/ansible/roles/hm_user_manager）。策略/订阅发现复用
# lib/mihomo/client-config.nix，与 nixos/sm 轨同一份逻辑。
#
# 与 NixOS 轨的唯一差异：sops-nix 在 HM 侧把模板渲染到
# ~/.config/sops-nix/secrets/rendered/（NixOS 是 /run/secrets/rendered），
# 所以显式传 selfProviderPath。
{
  config,
  lib,
  mylib,
  pkgs,
  ...
}:
let
  client = import ../../lib/mihomo/client-config.nix {
    inherit
      config
      lib
      mylib
      pkgs
      ;
    selfProviderTemplateName = "mihomo-self-provider.yaml";
    selfProviderPath = toString config.sops.templates."mihomo-self-provider.yaml".path;
    # PA 的 resolv.conf 归平台 Tailscale（MagicDNS）管，DNS 不经过 TUN；
    # 用 SNI 嗅探保证域名规则和代理按域名出网。
    sniffer = true;
  };

  dataDir = "/var/lib/mihomo";
in
{
  sops.templates."mihomo-client.yaml".content = client.templatesContent;
  sops.templates."mihomo-self-provider.yaml".content = client.selfProviderContent;

  systemd.user.services.mihomo = {
    Unit = {
      Description = "mihomo proxy client (TUN)";
      After = [ "sops-nix.service" ];
      Wants = [ "sops-nix.service" ];
    };

    Service = {
      # Country.mmdb 预置，否则 GEOIP,CN 会联网下载（PA 直连 GitHub 不通）。
      ExecStartPre = [
        "${pkgs.coreutils}/bin/mkdir -p ${dataDir}/providers"
        "${pkgs.coreutils}/bin/install -Dm644 ${pkgs.dbip-country-lite.mmdb} ${dataDir}/Country.mmdb"
      ];
      ExecStart = "${pkgs.mihomo}/bin/mihomo -d ${dataDir} -f ${
        config.sops.templates."mihomo-client.yaml".path
      }";
      Environment = [
        "HOME=${config.home.homeDirectory}"
        # mihomo 的 "home directory" 是 -d 指定的 dataDir，不是 $HOME；它的
        # SAFE_PATHS 检查也不解符号链接，所以要显式放行 sops 渲染目录本身。
        # %t 是 systemd user unit 的 runtime dir（/run/user/<uid>），避免 uid 硬编码。
        "SAFE_PATHS=${pkgs.zashboard}:${dataDir}:${
          builtins.dirOf (toString config.sops.templates."mihomo-self-provider.yaml".path)
        }:%t/secrets.d"
      ];
      Restart = "on-failure";
      RestartSec = "5";
    };

    Install.WantedBy = [ "default.target" ];
  };
}
