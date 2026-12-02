# nix-android 手机声明（apps + settings）。
#
# 来源优先级：F-Droid（first-class）> Play（存在性断言 + assist）> attended（人工维护）。
{
  device = {
    name = "redmi-n13p";
    abi = "arm64-v8a";
    user = 0;
  };

  apps = {
    # F-Droid 官方仓库
    fdroid.packages = [
      "org.fdroid.fdroid" # F-Droid 客户端
      "com.tailscale.ipn" # Tailscale
      "com.termux" # Termux
      "com.termux.nix" # nix-on-droid
      "io.homeassistant.companion.android.minimal" # Home Assistant
      "tech.lolli.toolbox" # ServerBox
      "org.localsend.localsend_app" # LocalSend
      "com.carriez.flutter_hbb" # RustDesk
      # "io.heckel.ntfy" # ntfy（暂不需要）
      # "io.nekohasekai.sfa" # sing-box for Android（暂不需要）
    ];

    # 非 F-Droid 官方源：Clash Meta 走 GitHub release
    release."com.github.metacubex.clash.meta".github = "MetaCubeX/ClashMetaForAndroid"; # Clash Meta for Android

    # Play 应用：只做存在性断言，缺失时用 android:phone:assist 人工安装
    play = [
      "dev.herdr.app" # Herdr
      # 未安装且暂不需要；需要时取消注释并用 nix:phone:assist 安装
      # "mark.via.gp" # Via 浏览器（国际版）
      # "com.google.android.googlequicksearchbox" # Google 搜索
      "com.tencent.mm" # 微信
      "com.eg.android.AlipayGphone" # 支付宝
      "com.taobao.taobao" # 淘宝
      "com.taobao.idlefish" # 闲鱼
      "com.sankuai.meituan" # 美团
      "com.tencent.weread" # 微信读书
      "com.tencent.wetype" # 微信输入法
      "com.tencent.hunyuan.app.chat" # 腾讯元宝
      "com.deepseek.chat" # DeepSeek
      "com.flomo.app" # flomo
      # "com.xiaomi.smarthome" # 米家（未安装）
      "com.autonavi.minimap" # 高德地图（预装）
      # "com.tencent.wework" # 企业微信（暂不需要）
      # "com.yf.smart.coros.dist" # COROS（暂不需要）
    ];

    # 小米应用商店安装且不在 F-Droid/Play 的应用：只断言存在
    attended = [
      "com.hpbr.bosszhipin" # BOSS 直聘
      "tv.danmaku.bili" # 哔哩哔哩
      "mark.via" # Via 浏览器（小米版）
    ];

    # 让 F-Droid 接管已装 F-Droid 应用的更新（installer of record）
    updaters.fdroid = "org.fdroid.fdroid";
    # 同版本也重装并标记 installer，强制接管历史安装（app 会重启）
    updaters.reown = true;

    # 反向漂移：报告未声明的第三方 app（只报告，不卸载）
    cleanup = "report";
  };

  # settings 当前值来自 adb 手工读取（import 在 HyperOS 上失败）。
  android = {
    darkMode = true;

    # Private DNS：opportunistic = 网络支持时自动 DoT，不支持则回落明文；
    # 如需固定 DoT，改成 "dns.alidns.com" 之类的主机名。
    privateDns = "opportunistic";

    defaultApps = {
      browser = "mark.via"; # 当前默认浏览器
      sms = "com.android.mms"; # 短信
      dialer = "com.android.contacts"; # 电话
      home = "com.miui.home"; # 桌面
    };

    settings = {
      # 锁屏显示通知（当前值 1）
      secure.lock_screen_show_notifications = 1;
      # 屏幕常亮：dumpsys power mScreenOffTimeoutSetting=2147483647
      system.screen_off_timeout = 2147483647;
    };

    # Data Saver 关闭（cmd netpolicy: restrict-background disabled）
    dataSaver.enabled = false;

    # 免打扰：settings global zen_mode=1 → priority
    doNotDisturb.mode = "priority";

    # 固定默认输入法：微信输入法
    inputMethod = {
      enabled = [ "com.tencent.wetype/.plugin.hld.WxHldService" ];
      default = "com.tencent.wetype/.plugin.hld.WxHldService";
    };

    # 后台保活：VPN/代理和自动化终端
    batteryOptimization.exempt = [
      "com.tailscale.ipn" # Tailscale
      "com.github.metacubex.clash.meta" # Clash Meta for Android
      "com.termux" # Termux
      "com.termux.nix" # nix-on-droid
    ];

    # 通知权限（Android 13+ 前台服务需要）
    # HyperOS 前置：开发者选项 → "USB 调试（安全设置）"；否则 shell 没有
    # GRANT_RUNTIME_PERMISSIONS，pm grant 会 SecurityException。
    permissions = {
      "com.termux".grant = [ "android.permission.POST_NOTIFICATIONS" ];
      "com.termux.nix".grant = [ "android.permission.POST_NOTIFICATIONS" ];
    };

    # 未声明（当前无需求）：appOps / locales / appLinks。
    # 系统预装包的 disable/uninstall 仍由 debloat.yml + droid.nu 管理：
    # nix-android 不做 pm uninstall --user，系统包 disable 也属 best-effort。
  };
}
