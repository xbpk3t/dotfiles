# 注意：本文件仅作为stylix的补充配置
{ pkgs, ... }:
let
  fontsData = import ../../../modules/fonts.nix { inherit pkgs; };
in
{
  # 修复 Chromium/Electron 应用字体模糊问题
  # 启用 stem darkening 以改善小字体在深色背景下的渲染
  # 参考: https://blog.aktsbot.in/no-more-blurry-fonts.html
  environment.sessionVariables = {
    FREETYPE_PROPERTIES = "cff:no-stem-darkening=0 autofitter:no-stem-darkening=0";
  };

  # https://mynixos.com/nixpkgs/options/fonts.fontconfig
  # all fonts are linked to /nix/var/nix/profiles/system/sw/share/X11/fonts
  fonts = {
    # use fonts specified by user rather than default ones
    # Stylix 已处理
    enableDefaultPackages = false;
    fontDir.enable = true;

    packages = fontsData.desktop;

    fontconfig = {
      # User defined default fonts
      # https://catcat.cc/post/2021-03-07/
      # 这部分stylix已经处理了，所以注释掉
      # [2025-10-20] 确实需要 fontconfig 来做 font的fallback处理。因为如果只配置stylix的font，无法适配很多网站的font，就很丑。
      defaultFonts = {
        serif = [
          # 西文: 衬线字体（笔画末端有修饰(衬线)的字体，通常用于印刷。）
          # family 名来自 pkgs.source-serif-pro 的 name table，不是包名。
          "Source Serif Pro"
          # 中文: 宋体（港台称明體）
          "Source Han Serif SC" # 思源宋体
          "Source Han Serif TC"
        ];
        # SansSerif 也简写做 Sans, Sans 在法语中就是「without」或者「无」的意思
        sansSerif = [
          # 西文: 无衬线字体（指笔画末端没有修饰(衬线)的字体，通常用于屏幕显示）
          "Source Sans Pro"
          # 中文: 黑体。用 LXGW Neo XiHei（霞鹜新晰黑）而不是 WenKai：
          # UI 需要黑体，WenKai 是楷体，放在 UI 链里笔画过细。
          "LXGW Neo XiHei"
          "Source Han Sans SC" # 思源黑体
          "Source Han Sans TC"
        ];
        # 等宽字体
        monospace = [
          # 中文
          "Maple Mono NF CN" # 中英文宽度完美 2:1 的字体
          "Source Han Mono SC" # 思源等宽
          "Source Han Mono TC"
          # 西文。注意 nerd-fonts.jetbrains-mono 的实际 family 名带空格：
          # "JetBrainsMono Nerd Font Mono"，不是 "JetBrains Mono"。
          "JetBrainsMono Nerd Font Mono"
        ];
        emoji = [ "Noto Color Emoji" ];
      };

      # Chrome/Wayland 字体优化设置
      # 抗锯齿 - 必须启用以减少字体发虚
      antialias = true;

      hinting = {
        enable = true; # 启用字体微调 - 对 Chrome 发虚问题很重要
        style = "slight"; # "slight" 更适合 Wayland 和 Chrome，减少发虚
        # 可选值: "none", "slight", "medium", "full"
        # "slight" 在高分辨率屏幕上提供最佳平衡
      };

      subpixel = {
        rgba = "rgb"; # IPS 屏幕使用 rgb 排列
        lcdfilter = "default"; # LCD 滤镜，改善子像素渲染
      };
    };
  };
}
