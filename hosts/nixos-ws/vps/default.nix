{ lib, ... }:
{
  imports = [
    # VPS 机器形态：grub/virtio/disko/firewall/fail2ban/require-sigs/部署 key。
    ../../_base/nixos-vps
    # ws 角色：GNOME 会话栈 + 桌面系统基线。
    ../../_base/nixos-desktop
  ];

  modules = {
    # 验证体没有电池/背光：关掉笔记本电源策略，其余桌面栈保留以验证真实 closure。
    desktop.power.enable = lib.mkForce false;

    # 两套 base 对 mihomo-client 的 mkDefault 相反（VPS=false / desktop=true），
    # 这里按 ws 桌面语义取 true，与真机保持一致。
    networking.mihomo-client.enable = lib.mkForce true;

    # 临时验证机不挂 Nezha（避免在 dashboard 留下一次性 agent 和固定 uuid）。
    infra.nezha.agent.enable = lib.mkForce false;
  };

  # GNOME 会启用 NetworkManager，而 VPS base 用 scripted DHCP；两者互斥，
  # 交给 NM 管单网卡 DHCP。
  networking.useDHCP = lib.mkForce false;

  services = {
    # 虚拟盘不支持 SMART/TRIM，关掉避免验证期出现预期内的失败 unit。
    smartd.enable = lib.mkForce false;
    fstrim.enable = lib.mkForce false;
  };
}
