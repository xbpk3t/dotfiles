# nixos-ws-vps: 买来的验证 VPS，临时刷 nixos-ws 配置。
# 验证完成后删除本节点 + 从 tailnet 删除设备（LUC-628）。
{
  kind = "nixos";
  system = "x86_64-linux";
  # 全新安装，用当前 stable 锚点。
  stateVersion = "26.05";

  comments = {
    lifecycle = "staging";
    online = false;
    owner = "lucas";
    hosting = {
      form = "vm";
      provider = "volcengine";
    };
  };

  tailscale = {
    # 公网机按 tag:vps 加入（用 vps join key），不占用 ws 的 tag。
    role = "vps";
  };

  ssh = {
    # 地址用 MagicDNS 名（节点名 = tailnet 设备名，join 后自动可解析），
    # 避免把 VPS 公网 IP 写进 git。
    host = "nixos-ws-vps";
  };

  deploy = {
    # 小 VPS 不本地构建：构建机建好、推 closure 过来。
    remoteBuild = false;
  };
}
