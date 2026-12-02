# nix-android 手机声明（第一阶段：apps）。
# settings / permissions / defaultApps 等第二阶段验证后再加。
#
# 来源优先级：F-Droid（first-class）> Play（存在性断言 + assist）> attended（人工维护）。
{
  device = {
    name = "xiaomi-2312dra50c";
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
      "mark.via.gp" # Via 浏览器（国际版）
      "com.google.android.googlequicksearchbox" # Google 搜索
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
      "com.xiaomi.smarthome" # 米家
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
  };
}
