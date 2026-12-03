# hm-aliyun: 厂商托管的 Aliyun PA 工作台（KVM microVM / dragonball）。
#
# 官方机器名：aliyun.local
# tailnet 节点名：aliyun
# tailnet IP：100.111.181.74
#
# 这台机器 root + full caps + ext4 rw，但 boot/kernel/sshd 归平台；
# 只能应用 Home Manager 层。因此 kind = "home"。
{
  kind = "home";
  system = "x86_64-linux";
  stateVersion = "26.05";

  # 厂商托管 PA：不与厂商更新竞争，保持手动部署。
  deploy = {
    driver = "ansible-hm";
    auto = false;
  };

  tailscale = {
    ip = "100.111.181.74";
    role = "vps";
    # Terraform 的 data.tailscale_device 按 Tailscale API hostname 查设备；
    # 新设备的 API hostname 是 aliyun-local，MagicDNS 仍是 aliyun。
    hostname = "aliyun-local";
  };

  # 平台只授权 root；sshd 当前是空密码 `none` 认证 + key。
  ssh.user = "root";
  # MagicDNS（aliyun.tailf19540.ts.net）；reset 换 IP 时不用改 meta。
  ssh.host = "aliyun";
}
