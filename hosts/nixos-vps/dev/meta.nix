# nixos-vps-dev: fleet-visible facts only.
# 节点名由路径 hosts/nixos-vps/dev 派生为 nixos-vps-dev；
# 不要在这里再写 hostName。
{
  kind = "nixos";
  system = "x86_64-linux";
  stateVersion = "24.11";

  comments = {
    lifecycle = "active";
    online = true;
    owner = "lucas";
    hosting = {
      form = "vm";
      provider = "racknerd";
    };
    billing = {
      endDate = null;
      autoRenew = true;
    };
    notes = "长期续费的 racknerd 机器（LA DC03），作为建站机使用，顺便也作为 fallback 的线路机。";
  };

  # 硬件事实：sysctl mode 与 limits profile 由 memGiB 统一派生。
  hardware = {
    cpuCores = 5;
    memGiB = 6;
    bwMbps = 800;
    rttMs = 150;
  };

  tailscale = {
    ip = "100.101.189.7";
    role = "vps";
  };

  # 公网 IPv4：singbox 服务地址仍从这里派生；as/rsshub 的 lucc.dev DNS
  # 已改为 agt tailnet relay（LUC-585），api 记录已删除，不再使用该 IP。
  # dev 不再跑 derper（DERP 只保留 agt，见 terranix.nix 的 derpMap）。
  publicIpv4 = "192.129.183.26";

  deploy = {
    remoteBuild = true;
    # dev 是无人值守 runner 所在机器；self-deploy 风险由 deploy-rs 的
    # magic rollback 兜底，每日 cron 仍作为兜底收敛。
    auto = true;
  };

  # Nezha 只允许一个 hub；agent 的 dashboard 地址从这里派生。
  nezha.hub = true;

  # 端口/path 由 lib/fleet 的 normalizeSingbox 补默认；
  # 这里只写真正变化的 label 与协议域名。
  singbox = {
    label = "LA-RN";
    hy2 = {
      domain = "hy2-nixos-vps-dev.lucc.dev";
    };
    vmessWs = {
      domain = "vmess-nixos-vps-dev.lucc.dev";
    };
    tuic = {
      domain = "tuic-nixos-vps-dev.lucc.dev";
    };
    anytls = {
      domain = "anytls-nixos-vps-dev.lucc.dev";
    };
  };
}
