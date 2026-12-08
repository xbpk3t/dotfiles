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
# 注意 VPS 也 import 了 home/nixos 且 xdg.enable = true，但不开本模块，
# 所以 VPS 上这两条 mime 指向不存在的 entry —— headless 无实际影响。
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
  options.modules.desktop.media.mpv.enable = lib.mkEnableOption "mpv (with scripts; MPRIS on Linux)";

  config = lib.mkIf cfg.enable {
    programs.mpv = {
      enable = true;

      # ⚠ 不要自己 override package。
      # HM 的 modules/programs/mpv.nix 在 package 保持默认时会自己
      # `pkgs.mpv.override { inherit scripts extraMakeWrapperArgs; }`；
      # 一旦这里写了自定义 package，scripts 就会被 assertion 拦下。
      #
      # yt-dlp 不用额外声明：nixpkgs 的 mpv 默认 youtubeSupport = true，
      # wrapper 的 fallbackBinPath 里已经带了 yt-dlp，可以直接贴 URL 播放；
      # sponsorblock 抽 YouTube 片段也靠它。

      # ── 脚本 ─────────────────────────────────────────────────────
      # sponsorblock：自动跳过 YouTube 赞助片段
      # modernz：现代 OSC 控制条，替代 mpv 自带界面（下面 config.osc 必须关）
      # thumbfast：进度条悬停缩略图，配合 modernz
      # mpv-image-viewer.image-positioning：mpv 当图片查看器时支持右键拖拽平移
      # mpris：仅 Linux，桌面媒体键 / GNOME 媒体控件
      scripts =
        (with pkgs.mpvScripts; [
          sponsorblock
          modernz
          thumbfast
          mpv-image-viewer.image-positioning
        ])
        ++ lib.optionals isLinux [ pkgs.mpvScripts.mpris ];

      # ── 主配置 ───────────────────────────────────────────────────
      config = {
        # 界面：modernz 接管控制条，必须同时关掉自带 OSC。
        # 只写 osc = "no" 而不装 modernz，会得到一个没有任何控件的窗口。
        osc = "no";
        border = "no"; # 无窗口边框（modernz 自绘）；不想要可删

        # 播放行为
        force-window = true; # 没有画面也开窗口（yazi opener 传了 --force-window，这里兜底）
        save-position-on-quit = true; # 退出时记住进度，下次接着看
        save-watch-history = "yes"; # 额外记录观看历史（g-h 可选），与上一行不冲突
        stop-screensaver = "yes"; # 播放时阻止熄屏 / 锁屏
        cursor-autohide = 100; # 100ms 后隐藏鼠标
        volume-max = 200; # 音量上限 200%
        # 切下一个文件时重置缩放/平移，避免上一个视频的放大状态被继承
        reset-on-next-file = "video-zoom,panscan,video-unscaled,video-rotate,video-align-x,video-align-y";

        # 解码：auto-safe 只在驱动明确声明安全的路径上硬解，比旧的 hwdec=true 稳。
        # GPU 型号确定后再按平台收紧（vaapi / nvdec / videotoolbox）。
        hwdec = "auto-safe";
        vo = "gpu-next"; # 新一代渲染器；驱动异常时改回 gpu
        profile = "gpu-hq"; # 高质量缩放

        # 音频后端按顺序尝试；macOS 只有 coreaudio
        ao = if isLinux then "pipewire,alsa" else "coreaudio";

        # 网络播放：直接贴 URL 时 yt-dlp 的格式选择
        ytdl-format = "bestvideo+bestaudio";

        # 音轨 / 字幕语言优先级（中文优先）
        alang = "zh,en,jpn";
        slang = "zh,en";

        # 截图：目录跟随 xdg.userDirs（Linux 由 home/nixos/xdg.nix 开；
        # macOS 用 HM 默认的 ~/Pictures）
        screenshot-directory = "${config.xdg.userDirs.pictures}/Screenshots";
        screenshot-format = "png";
        screenshot-png-compression = 4; # 0-10，越低越快、文件越大
        screenshot-template = "%x/screenshot-%F-T%wH.%wM.%wS-F%{estimated-frame-number}";
        screenshot-tag-colorspace = "yes";
        screenshot-high-bit-depth = "yes";

        # 可选：看 B 站 / YouTube 会员内容时取消注释（要求 cookies 文件存在）
        # ytdl-raw-options = "cookies=~/documents/yt-dlp-cookies.txt";

        # 关于 cache：旧配置里的 cache-default=4000000 单位是 KiB（≈3.8GB），不是 4MB。
        # mpv 默认缓存（约 75MB）已经够用；真要加大流媒体缓冲再开下面两行：
        # cache = "yes";
        # cache-default = 32768; # 32MB
      };

      # ── 快捷键 ───────────────────────────────────────────────────
      bindings = {
        # 滚轮调音量（默认是 seek）
        "AXIS_UP" = "add volume 2";
        "AXIS_DOWN" = "add volume -2";
        "Shift+UP" = "add volume 10";
        "Shift+DOWN" = "add volume -10";

        # Shift+←/→ 逐帧
        "Shift+RIGHT" = "frame-step";
        "Shift+LEFT" = "frame-back-step";

        # e/w 字幕延迟 ±42ms（约一帧）
        "e" = "add sub-delay +0.042";
        "w" = "add sub-delay -0.042";

        # b/n 音轨延迟 ±42ms
        "b" = "add audio-delay +0.042";
        "n" = "add audio-delay -0.042";

        # a 循环切换画幅比例
        "a" = "cycle-values video-aspect-override \"16:9\" \"4:3\" \"2.35:1\" \"-1\"";

        # y 开关去色带（低码率片源有用）
        "y" = "cycle deband";

        # 右键拖拽平移（mpv-image-viewer.image-positioning 提供）
        MBTN_RIGHT = "script-binding drag-to-pan";
      };

      # ── 按媒体类型自动切 profile ─────────────────────────────────
      # profile-cond 是 mpv 的 Lua 表达式（p 是属性表），不是 Nix 插值。
      profiles = {
        # 图片：原始尺寸显示、循环、无限时长，标题带分辨率
        image = {
          profile-cond = ''p["current-tracks/video"] and p["current-tracks/video"].image and not p["current-tracks/video"].albumart'';
          profile-restore = "copy-equal";
          video-unscaled = "yes";
          loop-file = "inf";
          image-display-duration = "inf";
          title = "\${media-title} [\${?width:\${width}x\${height}}]";
        };

        # 视频：目前没有额外选项，留作以后扩展（HDR / 色彩管理等）
        video = {
          profile-cond = ''p["current-tracks/video"] and not p["current-tracks/video"].image'';
          profile-restore = "copy-equal";
          # 注意：taskbar-progress 是 Windows 专属选项，Linux/macOS 写了会报 unknown option
        };
      };

      # ── modernz 界面选项 ─────────────────────────────────────────
      # 不写死颜色：全仓走 stylix，硬编码会在换主题时变成噪音
      scriptOpts.modernz = {
        idlescreen = "no"; # 空闲时不显示 logo 画面
        ontop_button = "no";
        speed_button = "yes";
        info_button = "no";
        fullscreen_button = "no";
        hover_effect = "color";
      };
    };
  };
}
