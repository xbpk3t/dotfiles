{ lib, ... }:
{
  imports = [
    ../../_base/nixos-desktop
    ./hardware.nix
    # 本地 build-vm 的验证变体（只影响 VM，不影响真机）。
    ./vm.nix
  ];

  # 多用户占位（LUC-645 Phase 5）：test 账号需要 OS 层存在，
  # home-manager.users.test 才有落点。刻意只在这台未到货机器上。
  #
  # 注意：users.mutableUsers = false 且这里没有密码 / SSH key，所以 test
  # 不能交互登录；它只用于验证 den 的 per-user HM 隔离。真要登录时补
  # hashedPasswordFile（sops）或 openssh.authorizedKeys.keys。
  users.users.test = {
    isNormalUser = true;
    home = "/home/test";
    description = "placeholder second user (LUC-645 Phase 5)";
  };

  # ── 旧 nixos-ws 的机器级策略（N3：原样搬来，到货实测再调）──
  boot.loader = {
    systemd-boot.enable = true;
    efi = {
      canTouchEfiVariables = true;
      efiSysMountPoint = "/boot";
    };
    timeout = 10;
  };

  networking = {
    # GNOME Wi-Fi 依赖 NetworkManager。
    #
    # 注意：dns 值最终会被 modules/nixos/infra/mihomo-client.nix mkForce 成
    # "none"（桌面层默认开 mihomo，NM 不能改 resolv.conf，否则 DHCP DNS 会绕过
    # TUN）。这里保留 systemd-resolved 是为了不依赖 mihomo 模块时的自解释性；
    # 若以后关掉 mihomo，删掉本文件的 dns 行即可回到默认。
    networkmanager = {
      enable = true;
      dns = "systemd-resolved";
      # 关闭 Wi-Fi 自动省电（否则挂机后 SSH 会明显变卡）。
      wifi.powersave = false;
    };
  };

  # 永不睡眠：只阻断 suspend/hibernate，不影响 poweroff / 桌面关机。
  systemd.sleep.settings.Sleep = {
    AllowSuspend = "no";
    AllowHibernation = "no";
    AllowSuspendThenHibernate = "no";
    AllowHybridSleep = "no";
  };

  services = {
    # 合盖/电源键不再尝试挂起，避免"尝试挂起被拒绝"的黑屏/提示。
    logind.settings.Login = {
      HandleLidSwitch = "ignore";
      HandleLidSwitchDocked = "ignore";
      HandlePowerKey = "ignore";
    };

    # 旧 ws 的 cron（rclone 同步 docs images 等）；需要 MTA 才能投递 MAILTO，
    # 未配置邮件服务时留空。
    cron = {
      enable = true;
      mailto = lib.mkDefault "";
    };
  };

  # TODO(lnxx20a): 到货后用 facter 确认 GPU 再决定——
  #   modules.hardware.nvidia.enable（旧机是 MX350 + legacy_470，新机未必有 dGPU）
  #   hardware.graphics.extraPackages（Intel iGPU media/compute runtime）
}
