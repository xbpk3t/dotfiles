# mpv 播放器。
#
# 为什么需要：home/base/devops/yazi.nix:153,158 的 `play` opener 调
# `mpv --force-window`，但全仓此前没有任何 mpv 安装点 —— 按 yazi 的播放键
# 就是 command not found。
#
# 定位：opt-in（默认关闭）。桌面 / homelab / macOS 打开，VPS 不开。
#
# mime 绑定不用在这里写：home/nixos/xdg.nix:88-89 已经声明了
# `audio/*` 和 `video/*` → `mpv.desktop`，缺的只是 mpv 这个包本身。
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.modules.desktop.media.mpv;
  inherit (pkgs.stdenv.hostPlatform) isLinux;
in
{
  options.modules.desktop.media.mpv.enable = lib.mkEnableOption "mpv (with MPRIS on Linux)";

  config = lib.mkIf cfg.enable {
    programs.mpv = {
      enable = true;

      # ⚠ 不要自己 override package。
      # HM 的 modules/programs/mpv.nix 在 package 保持默认时会自己
      # `pkgs.mpv.override { inherit scripts extraMakeWrapperArgs; }`；
      # 一旦这里写了自定义 package，上面两个选项就会被 assertion 拦下。
      #
      # yt-dlp 不用额外声明：nixpkgs 的 mpv 默认 youtubeSupport = true，
      # wrapper 的 fallbackBinPath 里已经带了 yt-dlp，可以直接贴 URL 播放。

      # MPRIS：让桌面媒体键 / GNOME 媒体控件能控制 mpv。
      # 只在 Linux 上有意义（macOS 走 Now Playing，这个脚本不适用）。
      scripts = lib.optionals isLinux [ pkgs.mpvScripts.mpris ];

      config = {
        # auto-safe：能硬解就硬解，但只走驱动明确声明支持的安全路径。
        # 旧的 `hwdec = true` 已不是合法值。
        hwdec = "auto-safe";
        # 没有窗口时也开一个（yazi 的 opener 传了 --force-window，这里是兜底）
        force-window = true;
        # 记住播放进度，下次接着看
        save-position-on-quit = true;
        # 滚轮可调音量的上限
        volume-max = 130;
      };
    };
  };
}
