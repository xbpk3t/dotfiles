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
    fdroid.packages = [
      "org.fdroid.fdroid"
      "com.tailscale.ipn"
      "org.kde.kdeconnect_tp"

      # "com.termux"
      # "com.termux.nix" # nix-on-droid-app
      # "io.homeassistant.companion.android.minimal" # Home Assistant
      # "tech.lolli.toolbox" # ServerBox
      # "org.localsend.localsend_app"
      # "com.carriez.flutter_hbb" # RustDesk
      # "io.heckel.ntfy"
      # "io.nekohasekai.sfa"
    ];

    # 非 F-Droid 官方源：Clash Meta 走 GitHub release
    # release."com.github.metacubex.clash.meta".github = "MetaCubeX/ClashMetaForAndroid"; # Clash Meta for Android

    # Play 应用：只做存在性断言，缺失时用 android:phone:assist 人工安装
    play = [
      "com.tencent.mm" # wechat
      "dev.herdr.app"
      "mark.via.gp"
      "com.flomo.app"
      "com.tencent.weread"
      "com.tencent.wetype"
      "com.autonavi.minimap" # 高德地图

      "com.deepseek.chat"
      "com.openai.chatgpt"
      # "com.tencent.hunyuan.app.chat" # 腾讯元宝

      "com.eg.android.AlipayGphone" # 支付宝
      "com.taobao.taobao"
      "com.taobao.idlefish" # 闲鱼
      "com.sankuai.meituan"

      # "com.xiaomi.smarthome" # 米家
      # "com.tencent.wework"
      # "com.yf.smart.coros.dist"
    ];

    # 小米应用商店安装且不在 F-Droid/Play 的应用：只断言存在
    attended = [
      "com.hpbr.bosszhipin" # BOSS 直聘
      # "tv.danmaku.bili" # 哔哩哔哩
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
      # "com.github.metacubex.clash.meta" # Clash Meta for Android
      # "com.termux" # Termux
      # "com.termux.nix" # nix-on-droid
    ];

    # 通知权限（Android 13+ 前台服务需要）
    # HyperOS 前置：开发者选项 → "USB 调试（安全设置）"；否则 shell 没有
    # GRANT_RUNTIME_PERMISSIONS，pm grant 会 SecurityException。
    # permissions = {
    #   "com.termux".grant = [ "android.permission.POST_NOTIFICATIONS" ];
    #   "com.termux.nix".grant = [ "android.permission.POST_NOTIFICATIONS" ];
    # };

    # 未声明（当前无需求）：appOps / locales / appLinks。
    # 系统预装包的 disable/uninstall 仍由 debloat.yml + droid.nu 管理：
    # nix-android 不做 pm uninstall --user，系统包 disable 也属 best-effort。
  };
}
