# NixOS 桌面类型层：GUI 会话栈 + 自有 NixOS 机器的系统基线。
#
# 消费者：hosts/nixos-ws/*（vps 验证体 + 真机）、将来的 hosts/nixos-homelab/*。
#
# 边界：
#   - 本层拥有：capability imports、桌面/内核能力开关、resolved、nix-tools、
#     tailscale、mihomo-client、system.stateVersion。
#   - 机器/安装结果留在节点：引导器、磁盘/fileSystems、hardware/facter、GPU、
#     网卡形态（NetworkManager vs networkd）。
#   - 本层开关一律 mkDefault，节点用普通赋值覆盖；VPS 验证体用 mkForce 关掉
#     笔记本向的 power/TLP。
#
# 为什么这里没有 bluetooth-initrd（T9，2026-12-06 决定）：
#   1. 24G 迷你主机的 root 不加密（无 LUKS），开机不需要在 initrd 阶段输密码。
#      bluetooth-initrd 的唯一用途是「root 解锁前能用蓝牙键盘敲密码」，前提
#      是存在这个密码提示；没有提示就没有需求。
#   2. 「主要靠远程访问」不构成理由：sunshine/VNC/RDP 全是用户态服务，要等
#      root 解锁、systemd 起来之后才可用。真加密了它们恰恰进不去 —— 机器会
#      卡在 initrd 等人输密码，这才是死锁。反过来说，root 不加密就没有这个
#      死锁，也就不需要蓝牙键盘的兜底。
#   3. ⚠ 如果将来给 desktop 加 LUKS，必须同时加 bluetooth-initrd
#      （modules/nixos/hardware/bluetooth-initrd.nix），或者保证这台机器常备
#      一把 USB 键盘。否则无内置键盘的机器会锁死在 initrd，远程也进不去。
{
  globals,
  hostMeta,
  inputs,
  lib,
  mylib,
  stateVersion,
  ...
}:
{
  imports = [
    inputs.sops-nix.nixosModules.sops
    ../../../modules/nixos/os
    ../../../modules/nixos/desktop
    ../../../modules/nixos/hardware
    ../../../modules/nixos/infra
    (mylib.relativeToRoot "secrets/default.nix")
    # disko 必须无条件 import：imports 在 module 求值前展开，条件依赖 config
    # 会触发 infinite recursion。布局本身在 disko.nix 里用 mkIf 控制生效与否。
    inputs.disko.nixosModules.disko
    ./disko.nix
  ];

  networking = {
    hostName = lib.mkDefault hostMeta.hostName;
    inherit (globals.networking) nameservers;
    useHostResolvConf = lib.mkForce false;
  };

  services.resolved = {
    enable = true;
    settings.Resolve.FallbackDNS = globals.networking.nameservers;
  };

  system.stateVersion = lib.mkDefault stateVersion;

  # rex 的个人 server 是 systemd user service：登录时起、登出时停。要让 Mac 随时
  # 连得回来，必须开 linger（等价 loginctl enable-linger）。只影响用户级 unit 的
  # 生命周期，不改变登录行为。
  users.users.${globals.identity.user.username}.linger = true;

  # 旧 nixos-ws 的系统开关（N3：原有项整批搬过来，防止漏项）。
  boot.enableContainers = true;

  modules = {
    # 物理机的硬件能力。desktop 类型层意味着「人摸得到的台机/笔记本」，
    # 蓝牙是这类机器的硬件能力，与 GNOME 无关（见 modules/nixos/hardware/bluetooth.nix）。
    # 无蓝牙硬件的机器/VPS 用 mkForce false 关掉，见 hosts/nixos-ws/vps。
    hardware.bluetooth.enable = lib.mkDefault true;

    # 系统级加固（T6 优先 4 项）：speechd / nix-daemon OOM / strict shell checks /
    # nix-ld + AppImage binfmt。strictShellChecks 先不开，见 modules/nixos/os/hardening.nix。
    os.hardening.enable = lib.mkDefault true;

    os = {
      # 桌面内存压力比 VPS 更容易被浏览器/构建/容器同时打满；
      # earlyoom 兜全局耗尽，systemd-oomd 兜单个 cgroup 假死。
      #
      # ⚠ prefer/avoid 是 list option：这里的普通赋值会整体替换
      # modules/nixos/os/earlyoom.nix 的 default，而不是追加。所以下面的
      # 列表必须包含该模块默认值里仍需要保留的项（MainThread /
      # [.]claude-wrapped / herdr-core / Xvfb / x11vnc / openbox）。
      earlyoom = {
        enable = true;
        prefer = [
          "chromium"
          "chrome"
          "node"
          "nix.*"
          "cargo"
          "rustc"
          "java"
          "claude"
          # 来自 earlyoom.nix 默认值：claude 的包装进程和 JVM/Electron 主线程。
          "MainThread"
          "[.]claude-wrapped"
        ];
        avoid = [
          "systemd"
          "sshd"
          "gnome-shell"
          "gnome-session"
          "Xwayland"
          "dbus-daemon"
          # 来自 earlyoom.nix 默认值：herdr-core 是会话控制面，杀掉只能 reboot。
          "herdr-core"
          "Xvfb"
          "x11vnc"
          "openbox"
        ];
      };
      fhs.enable = true;
      journald.enable = true;
      logind.enable = true;
      ntp.enable = true;
      openssh.enable = true;
      vm.enable = true;
    };

    desktop = {
      gnome.enable = true;
      audio.enable = true;
      # 输入法框架 + 默认引擎（WowType，菜单 modules.desktop.fcitx5.wowtype.enable）。
      fcitx5.enable = true;
      openssh-desktop.enable = true;
      # 笔记本/台机电源策略（TLP/upower）。VPS 验证体 mkForce false。
      power.enable = lib.mkDefault true;
      # 外设：fwupd / thermald / 打印 / 扫描 / 指纹。VPS 没有外设，单独覆盖。
      peripherals.enable = lib.mkDefault true;
      # 桌面安全便捷：GPG agent + seahorse。
      security.enable = lib.mkDefault true;
      tuptime.enable = true;
      vm.enable = true;
    };

    infra.nix-tools = {
      enable = true;
      # 桌面默认 GC；VPS 等角色层（plain 赋值）可以覆盖。
      gc = {
        keepGenerations = lib.mkDefault 3;
        maxAge = lib.mkDefault "7d";
        dates = lib.mkDefault "daily";
      };
    };

    networking = {
      tailscale.enable = lib.mkDefault true;
      mihomo-client.enable = lib.mkDefault true;
    };

    # rustnet：TUI 需要 cap_net_raw/bpf/perfmon，由 security.wrappers 安装。
    # 这里打开后，home/base/os/network.nix 不再装裸包（避免 shadow wrapper）。
    infra.rustnet.enable = lib.mkDefault true;
  };
}
