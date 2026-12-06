{
  lib,
  config,
  pkgs,
  ...
}:
with lib;
let
  cfg = config.modules.desktop.gnome;
in
{
  options.modules.desktop.gnome = {
    enable = mkEnableOption "GNOME desktop";
  };

  config = mkIf cfg.enable {
    systemd.defaultUnit = "graphical.target";

    # Experimental：显示已连接设备的电量；FastConnectable：重连更快，代价是略增待机功耗。
    # 不写 Policy.AutoEnable：NixOS 的 bluetooth 模块已把它默认成 cfg.powerOnBoot（默认 true）。
    # 想关自动启用就设 hardware.bluetooth.powerOnBoot = false，不要直接覆盖 INI。
    hardware.bluetooth = {
      enable = true;
      settings.General = {
        Experimental = true;
        FastConnectable = true;
      };
    };

    services = {
      xserver = {
        enable = true;
      };

      displayManager.gdm = {
        enable = true;
        # GNOME 50: gdm.wayland 选项已移除（Wayland 默认且不可关）
        # wayland = true;
      };

      desktopManager = {
        gnome.enable = true;
      };

      gnome = {
        gnome-keyring.enable = true;
        # 用 gnome-keyring 的 gcr-ssh-agent 作为桌面会话的 ssh-agent。
        # 之前显式关掉它，结果是：programs.ssh 里写了 addKeysToAgent = "yes"，
        # 但会话里根本没有 SSH_AUTH_SOCK，git push / deploy-rs 无法免密。
        # gcr-ssh-agent 与 programs.ssh.startAgent 互斥（上游有 assertion），
        # 桌面用前者：它和 GNOME 登录/解锁集成，且能在锁屏后保持 key。
        gcr-ssh-agent.enable = true;
      };

      # 确保 greetd/其他 DM 不再启用，避免冲突
      # GNOME 走 gdm + gnome-shell，Wayland 优先
      greetd.enable = false;

      # 挂载/回收站等桌面功能
      # GNOME 的回收站/挂载/网络位置依赖它，NixOS gnome 模块未必自动开启，建议保留。
      gvfs.enable = true;
      udisks2.enable = true;
      # 开缩略图守护进程（会自动带上对应包）
      tumbler.enable = true;

      # enable bluetooth & gui pairing tools - blueman
      # or you can use cli:
      # $ bluetoothctl
      # [bluetooth] # power on
      # [bluetooth] # agent on
      # [bluetooth] # default-agent
      # [bluetooth] # scan on
      # ...put device in pairing mode and wait [hex-address] to appear here...
      # [bluetooth] # pair [hex-address]
      # [bluetooth] # connect [hex-address]
      # Bluetooth devices automatically connect with bluetoothctl as well:
      # [bluetooth] # trust [hex-address]
      blueman.enable = true;
    };

    # GNOME 依赖 dconf
    programs.dconf.enable = true;

    # GNOME 常用工具与扩展
    #
    # 注意：dconf 里的 `enabled-extensions`（home/nixos/gnome.nix）只负责
    # “启用”，扩展包必须真的装进 profile，否则 GNOME Shell 会静默忽略。
    # 之前这里只列了注释，导致 dash-to-dock / tiling-assistant / caffeine /
    # clipboard-indicator / appindicator 全部静默失效（装了没启用、启用了没装）。
    environment.systemPackages = with pkgs; [
      gnomeExtensions.appindicator
      gnomeExtensions.clipboard-indicator
      gnomeExtensions.dash-to-dock
      gnomeExtensions.tiling-assistant
      gnomeExtensions.caffeine
      # user-themes 由 stylix 的 gnome target 安装；显式列出更安全，
      # stylix 关掉时主题仍然可用。
      gnomeExtensions.user-themes
      # 顶栏显示 CPU/内存/温度/网络，替代 bottom 的用途（luck 不要 bottom）。
      gnomeExtensions.vitals
      # 面板/概览模糊。与 stylix 可能有视觉冲突，不需要时在 home 层从
      # enabled-extensions 里去掉即可（包留着不影响）。
      gnomeExtensions.blur-my-shell
    ];

    # KDE Connect 端口仅在 GNOME 桌面启用时开放
    networking.firewall = {
      allowedTCPPorts = [
        1714
        1764
      ];
      allowedUDPPorts = [
        1714
        1764
      ];
    };
  };
}
