{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.modules.desktop.chromium;
in
{
  options.modules.desktop.chromium = with lib; {
    enable = mkEnableOption "Chromium Enable";
  };

  config = lib.mkIf cfg.enable {
    programs.chromium = {
      enable = true;

      # Widevine 是 Netflix / Spotify / 部分受 DRM 保护的课程站点所需的 CDM。
      # 注意：override 之后 package 不再是 HM 的默认值，此时 programs.chromium
      # 的 scripts / extraMakeWrapperArgs 会被 assertion 拦下；本模块只用
      # commandLineArgs，不受影响。
      package = pkgs.chromium.override { enableWideVine = true; };

      # ⚠ 同名 switch 只保留最后一个值：`--enable-features` 写两条时后者会
      # 整体覆盖前者（不是追加）。所以所有 feature 必须合并进同一条。
      commandLineArgs = [
        # ── Wayland / 输入法 ─────────────────────────────────────────────
        # https://wiki.archlinux.org/title/Chromium#Native_Wayland_support
        "--ozone-platform-hint=auto"
        "--ozone-platform=wayland"
        # 让它按 Gtk4 跑，fcitx5 才能在 Chromium 内上屏
        # （目前只有 chromium/chrome 支持，electron 不支持）
        "--gtk-version=4"
        # 走 text-input-v1；kwin 5.27 / weston 可用
        "--enable-wayland-ime"

        # ── 字体渲染 ─────────────────────────────────────────────────────
        # 解决 Wayland 下字体发虚
        "--enable-font-antialiasing=1"
        # 禁用 Skia 运行时优化，改善字体渲染
        "--disable-skia-runtime-opts"
        # 防止 GPU 进程崩溃后字体变糊
        "--disable-gpu-process-crash-limit"
        # 某些情况下可改善字体渲染
        "--disable-lcd-text"
        # 改善 GPU 内存缓冲，提升渲染质量
        "--enable-native-gpu-memory-buffers"

        # 强制 1x 缩放。默认注释：HiDPI 外接屏上会变成"字太小"。
        # "--force-device-scale-factor=1"

        # ── 安全 / 隐私 ──────────────────────────────────────────────────
        # 关掉超链接审计 ping（点外链时向目标站点回传）
        "--no-pings"
        # 关掉域名可靠性遥测上报
        "--disable-domain-reliability"
        # 关掉崩溃上传
        "--no-crash-upload"
        # 不允许站点自动拉起本机服务
        "--no-service-autorun"
        # 组件更新器强制加密传输
        "--component-updater=require_encryption"
        # 密码交给 GNOME keyring（gnome-keyring 由 GNOME 模块启用）
        "--password-store=gnome-libsecret"

        # 关掉账号同步。默认注释：真用了同步之后打开它会静默断掉同步且不报错。
        # "--disable-sync"

        # ── features（必须合并成一条）──────────────────────────────────────
        # FontPrefs：字体偏好；WebUIDarkMode：内置页面跟随暗色；
        # UseOzonePlatform：Wayland 下走 Ozone；其余为隐私 / 隔离项。
        "--enable-features=FontPrefs,WebUIDarkMode,UseOzonePlatform,PartitionVisitedLinkDatabase,StrictOriginIsolation,ReduceAcceptLanguage,LocalNetworkAccessChecksWebRTC,OpaqueResponseBlockingErrorsForAllFetches"

        # 显式关掉的 features 同样只能有一条（同一个"最后一个赢"规则）。
        "--disable-features=BrowsingTopics,AttributionReporting,Fledge,OptimizationHints,OptimizationHintsFetching,AutofillServerCommunication,EnableHyperlinkAuditing,MediaRouter,EnableSnippets,PreloadMediaEngagementData,MediaEngagementBypassAutoplayPolicies,WebRtcAllowInputVolumeAdjustment,AutofillPaymentCardBenefits,AutofillPaymentCvcStorage,TpcdHeuristicsGrants"

        # 启用硬件加速 - vulkan api（可选，暂不启用）
        # "--enable-features=Vulkan"
      ];

      # Extensions (using extension IDs from Chrome Web Store)
      extensions = [
        # AdGuard AdBlocker
        { id = "bgnkhhnnamicmpeenaelnjfhikgbkllg"; }

        # Easy Scraper
        { id = "cljbfnedccphacfneigoegkiieckjndh"; }

        # Immersive Translate
        { id = "bpoadfkcbjbfhfodiogcnhhhpibjhbnh"; }

        # OneTab
        { id = "chphlpgkkbolifaimnlloiipkdnihall"; }

        # Recent Tabs
        { id = "ocllfmhjhfmogablefmibmjcodggknml"; }

        # Wappalyzer
        { id = "gppongmhjkpfnbhagpmjfkannfbllamg"; }

        # Authenticator
        { id = "bhghoamapcdpbohphigoooaddinpkbai"; }
        # Vimium (vim-like navigation)
        #      {id = "dbepggeogbaibhgnhhndojpepiihcmeb";}
      ];
    };
  };
}
