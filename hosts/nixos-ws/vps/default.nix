{ lib, ... }:
{
  imports = [
    # VPS 机器形态：grub/virtio/disko/firewall/fail2ban/require-sigs/部署 key。
    ../../_base/nixos-vps
    # ws 角色：GNOME 会话栈 + 桌面系统基线。
    ../../_base/nixos-desktop
  ];

  modules = {
    # 验证体跑在 VM 里，没有蓝牙芯片：desktop base 的 mkDefault true 在这里关掉。
    # blueman 仍随 gnome 开，但没有 bluez/bluetoothd 时它只是空壳，不影响求值。
    hardware.bluetooth.enable = lib.mkForce false;

    # 验证体没有电池/背光/打印机/扫描仪/指纹：关掉笔记本向的桌面能力，
    # 其余桌面栈保留以验证真实 closure。
    # Phase 6：只取 nyx 的 CachyOS 内核，关掉 ananicy/scx，保持单变量。
    desktop = {
      power.enable = lib.mkForce false;
      peripherals.enable = lib.mkForce false;
      scx.enable = false;
      ananicy.enable = false;
    };

    # 内核变体在 os 层（不是 desktop 能力）：VPS 也能选内核，
    # 只是这台验证体跟着真机保持同一内核变量。
    os.kernel = {
      variant = "cachyos";
      cachyosVariant = "linux_cachyos";
    };

    # 两套 base 对 mihomo-client 的 mkDefault 相反（VPS=false / desktop=true），
    # 这里按 ws 桌面语义取 true，与真机保持一致。
    networking.mihomo-client.enable = lib.mkForce true;

    # 临时验证机不挂 Nezha（避免在 dashboard 留下一次性 agent 和固定 uuid）。
    infra.nezha.agent.enable = lib.mkForce false;
  };

  # 这台机器同时 import 两个 base：磁盘布局只能取一份。VPS 形态沿用
  # nixos-vps 的 ext4 + swap 布局，关掉桌面 base 的 btrfs 四子卷；
  # 两套都开会在 fileSystems."/".fsType 上直接冲突（ext4 vs btrfs）。
  modules.disk.desktopLayout.enable = lib.mkForce false;

  # 这台机器 import 了 VPS base，它的 headless 默认会关掉 fontconfig
  # （fonts.fontconfig.enable = mkDefault false）。但这里是桌面验证体，
  # GNOME 在跑；fontconfig 关掉会让 /etc/fonts 不生成，中文 fallback 失效。
  fonts.fontconfig.enable = lib.mkForce true;

  # VPS base 用 scripted DHCP；GNOME 桌面需要 NetworkManager 接管网卡。
  # 两者互斥：关掉 scripted DHCP，并显式启用 NM（nixpkgs 的 GNOME 模块
  # 不会自动开 NetworkManager）。否则刷完没有任何 DHCP 客户端，机器无 IP。
  networking = {
    networkmanager = {
      enable = true;
      dns = "systemd-resolved";
    };
    useDHCP = lib.mkForce false;
  };

  services = {
    # 虚拟盘不支持 SMART/TRIM，关掉避免验证期出现预期内的失败 unit。
    smartd.enable = lib.mkForce false;
    fstrim.enable = lib.mkForce false;
  };

  # 从 Mac 经 tailnet 用 RDP 看 GNOME（GNOME Remote Desktop 的 headless
  # remote-login 模式，官方支持无 GPU 服务器，不需要 vkms）。
  # 只对 tailscale0 放行，不暴露公网。
  networking.firewall.interfaces.tailscale0.allowedTCPPorts = [ 3389 ];

  # GDM 未登录时会尝试自动挂起；headless 验证期间禁掉。
  systemd.sleep.settings.Sleep = {
    AllowSuspend = "no";
    AllowHibernation = "no";
    AllowSuspendThenHibernate = "no";
    AllowHybridSleep = "no";
  };
}
