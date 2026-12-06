{
  lib,
  config,
  ...
}:
let
  cfg = config.modules.desktop.gnome or { enable = false; };
in
{
  options.modules.desktop.gnome = {
    enable = lib.mkEnableOption "Home-layer tweaks for GNOME session";
  };

  config = lib.mkIf cfg.enable {
    services.kdeconnect = {
      enable = true;
      indicator = true;
    };

    # portal 归 NixOS 层（modules/nixos/desktop/portal.nix）统一管理；
    # 这里不再重复定义 config.common.default，避免两份配置静默分叉。

    # GNOME 体验调优（通过 dconf，集中常用手感项）
    dconf.settings = {
      # 键盘：Caps 变 Ctrl，保留其他布局选项
      "org/gnome/desktop/input-sources" = {
        xkb-options = [ "caps:ctrl_modifier" ];
      };

      # 触控板：轻触和自然滚动
      "org/gnome/desktop/peripherals/touchpad" = {
        tap-to-click = true;
        natural-scroll = true;
      };

      # 分数缩放试验特性（必要时可关）
      "org/gnome/mutter" = {
        experimental-features = [ "scale-monitor-framebuffer" ];
      };

      # 声明式启用 GNOME Shell 扩展
      # gnome-extensions list --enabled
      "org/gnome/shell" = {
        disable-user-extensions = false;
        enabled-extensions = [
          "appindicatorsupport@rgcjonas.gmail.com"
          "clipboard-indicator@tudmotu.com"
          "dash-to-dock@micxgx.gmail.com"
          "tiling-assistant@leleat-on-github"
          "caffeine@patapon.info"
          "user-theme@gnome-shell-extensions.gcampax.github.com"
          # 顶栏资源监控（替代 bottom）；包在 modules/nixos/desktop/gnome.nix 安装。
          "Vitals@CoreCoding.com"
          # 面板/概览模糊；与 stylix 的视觉风格可能打架，不想要就删这一行。
          "blur-my-shell@aunetx"
        ];
      };

      # 夜灯：22:00–07:00，3800K
      "org/gnome/settings-daemon/plugins/color" = {
        night-light-enabled = true;
        night-light-schedule-from = 22.0;
        night-light-schedule-to = 7.0;
        night-light-temperature = 3800;
      };

      # 电源：插电 60 分钟后休眠（按需调整）
      "org/gnome/settings-daemon/plugins/power" = {
        sleep-inactive-ac-timeout = 3600;
      };

      # Dock：底部、自动隐藏、非固定宽度
      "org/gnome/shell/extensions/dash-to-dock" = {
        dock-fixed = false;
        dock-position = "BOTTOM";
        intellihide = true;
      };
    };
  };
}
