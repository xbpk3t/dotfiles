{
  pkgs,
  lib,
  config,
  mylib,
  ...
}:
let
  cfg = config.modules.desktop.power;
  powerProfile = mylib.desktopPowerProfile;

  # TLP's profile identifiers. The parameter suffixes are _AC/_BAT/_SAV, but
  # the values below are what TLP_PROFILE_AC/BAT/DEFAULT expect.
  profileToTlp = {
    steady = "SAV";
    bal = "BAL";
    perf = "PRF";
  };

  # Settings that do not change between steady/bal/perf.
  #
  # The three profiles themselves live in lib/desktop-power-profile.nix; TLP
  # suffixes are profile names, not power sources:
  #   _AC = perf, _BAT = bal, _SAV = steady.
  commonSettings = {
    # Battery health: keep the same thresholds in every profile. A performance
    # profile is about CPU/fan behaviour, not about charging the battery to
    # 100% and leaving it there.
    #
    # 阈值做成 option 而不写死：这是唯一随机器型号变的值（哪些机型认 BAT0
    # 阈值取决于它的 ACPI/固件，lenovo 与其它厂商的语义也不完全一致）。
    START_CHARGE_THRESH_BAT0 = cfg.chargeThreshold.start;
    STOP_CHARGE_THRESH_BAT0 = cfg.chargeThreshold.stop;
    RESTORE_THRESHOLDS_ON_BAT = 1;

    # Bluetooth mice disconnect quickly with autosuspend; keep it off.
    USB_AUTOSUSPEND = 0;

    # Device-level power management. power-saver falls back to the _BAT value
    # for features that have no _SAV parameter.
    RUNTIME_PM_ON_AC = "on";
    RUNTIME_PM_ON_BAT = "auto";
    SATA_LINKPWR_ON_AC = "med_power_with_dipm";
    SATA_LINKPWR_ON_BAT = "min_power";
    SOUND_POWER_SAVE_ON_AC = 0;
    SOUND_POWER_SAVE_ON_BAT = 1;
  };
in
{
  # ⚠ 无电池的机器（24G 迷你主机 / VPS / 容器）在 host 层显式关掉：
  #     modules.desktop.power.enable = false;
  #   不关不会报错，但 tlp.service 会白跑、并可能改掉 CPU governor。
  #   `hosts/_base/nixos-desktop/default.nix` 是 mkDefault true，所以必须显式覆盖。
  options.modules.desktop.power.enable =
    lib.mkEnableOption "desktop power management (TLP / upower / powertop)";

  options.modules.desktop.power = {
    acProfile = lib.mkOption {
      type = lib.types.enum [
        "steady"
        "bal"
        "perf"
      ];
      default = "bal";
      description = ''
        TLP profile used while on AC. steady/bal/perf map to TLP's
        power-saver/balanced/performance profiles; the GNOME power panel can
        still switch at runtime.
      '';
    };

    batteryProfile = lib.mkOption {
      type = lib.types.enum [
        "steady"
        "bal"
        "perf"
      ];
      default = "steady";
      description = "TLP profile used while on battery.";
    };

    defaultProfile = lib.mkOption {
      type = lib.types.enum [
        "steady"
        "bal"
        "perf"
      ];
      default = "bal";
      description = "TLP profile used when autoSwitch = \"off\" or no power supply is detected.";
    };

    autoSwitch = lib.mkOption {
      type = lib.types.enum [
        "smart"
        "auto"
        "off"
      ];
      default = "smart";
      description = ''
        TLP_AUTO_SWITCH. smart (2) keeps a profile selected manually in the
        GNOME power panel across charger plug/unplug; auto (1) always switches
        to acProfile/batteryProfile; off (0) never switches and uses
        defaultProfile.
      '';
    };

    # 充电阈值。TLP 把它写进 BAT0 的 charge_control_*；固件不支持的机器
    # 只会忽略，不会报错（所以 mini PC / VPS 开着也不会炸）。
    chargeThreshold = {
      start = lib.mkOption {
        type = lib.types.ints.between 0 100;
        default = 75;
        description = ''
          START_CHARGE_THRESH_BAT0：电池降到这个百分比以下才开始充。
          默认 75：日常插电时把电池停在 75–80%，避免长期满电存放。
        '';
      };

      stop = lib.mkOption {
        type = lib.types.ints.between 0 100;
        default = 80;
        description = "STOP_CHARGE_THRESH_BAT0：充到这个百分比就停（必须 ≥ start）。";
      };
    };
  };

  # [Archlinux 笔记本省电设置 - 少数派](https://sspai.com/post/101744)
  # 启用 powertop、TLP、upower、CPU governor 以及键盘背光 udev 规则
  # 针对笔记本，VPS 没有电池/背光，额外服务 (`powertop.service`, `tlp.service`) 只会占资源，还可能修改 CPU governor 影响性能稳定性

  # [2025-12-23]
  # 之前配置文件里有 TLP, Powertop, cpuFreqGovernor 三套“管控 CPU/省电”的东西，所以会互相覆盖。最终决定只保留TLP，移除其他两项。
  # 为何选择TLP，具体说明
  ## Linux中有 TLP、PPD、Powertop、auto-cpufreq、cpuFreqGovernor 这些省电相关工具
  ## TLP完全支持以下比较项，而其他工具则或多或少都有一些不支持的，所以选择TLP
  ## CPU 策略 (governor/EPP/boost)
  ## 设备级省电 (PCIe/SATA 等)
  ## USB autosuspend/黑名单
  ## Wi-Fi 省电
  ## AC/BAT 自动切换

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [ pkgs.powertop ];

    # 阈值反了只会在充电时卡住，不会报错，所以这里显式挡一下。
    assertions = [
      {
        assertion = cfg.chargeThreshold.start <= cfg.chargeThreshold.stop;
        message = "modules.desktop.power.chargeThreshold.start 必须 <= stop";
      }
    ];

    services = {
      # TLP owns CPU/platform profiles; PPD must stay off or the two fight.
      # tlp-pd exposes the PPD-compatible D-Bus API, so GNOME's power panel
      # still gets performance/balanced/power-saver.
      power-profiles-daemon.enable = false;

      # 电池信息/桌面电源事件（一般建议开着）
      upower.enable = true;

      # https://linrunner.de/tlp/index.html
      tlp = {
        enable = true;
        pd.enable = true;

        # The profile table supplies the _AC/_BAT/_SAV groups; commonSettings
        # supplies everything that is profile-independent.
        settings =
          commonSettings
          // {
            TLP_PROFILE_AC = profileToTlp.${cfg.acProfile};
            TLP_PROFILE_BAT = profileToTlp.${cfg.batteryProfile};
            TLP_PROFILE_DEFAULT = profileToTlp.${cfg.defaultProfile};
            TLP_AUTO_SWITCH =
              {
                smart = 2;
                auto = 1;
                off = 0;
              }
              .${cfg.autoSwitch};
          }
          // powerProfile.mkSettings [
            "perf"
            "bal"
            "steady"
          ];
      };
    };

    # TLP owns the governor. Keep powerManagement enabled for the rest of the
    # NixOS integration, but do not let it set a global governor too.
    powerManagement = {
      enable = true;
      cpuFreqGovernor = null;
      powertop.enable = false;
    };
  };

  # Kernel parameters for AMD CPUs: enable active mode for better power management
  # This assumes an AMD CPU; remove if using Intel
  # [2025-12-23] 注释该配置
  #  boot.kernelParams = [
  #    # 告诉ACPI固件，当前运行linux。解决ACPI兼容性问题。
  #    "acpi_osi=Linux"
  #    # passive/active 分别是 省电模式、性能模式。如果不填就是自动调度。
  #    "intel_pstate=active"
  #  ];

  # 使用 services.udev.extraRules 来设置默认亮度
  # 这里要注意不同品牌的机器，这里的 /sys/class/leds/platform 这部分参数不同。之后再做优化。
  # 默认关闭键盘背光灯
  # [2025-12-23] 注释该配置
  #  services.udev.extraRules = ''
  #    SUBSYSTEM=="leds", ATTR{name}=="platform::kbd_backlight", RUN+="${pkgs.coreutils}/bin/echo 0 > /sys/class/leds/platform::kbd_backlight/brightness"
  #  '';
}
