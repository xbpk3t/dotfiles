# 跨平台字体包清单
#
# cross:  两端都安装的核心字体
# linux:  NixOS 额外安装的字体（含 cross）
#
# macOS（nix-darwin）上用 fonts.packages 装到 /Library/Fonts/Nix Fonts，
# Linux（NixOS）上用 fonts.packages 系统级安装。
#
# 重要：`modules/nixos/desktop/fonts.nix` 的 `fontconfig.defaultFonts` 里
# 写的 family 名必须能在下面这个列表里找到，否则 fontconfig 每次解析都
# 先失败一次再 fallback。改动本文件时请同步检查那边。
#
# PingFang：`pkgs.apple-pingfang` 曾在 dc11d4dc 加入、22d3bcd6 移除
# （当时理由是"只被 stylix 注释引用"）。它的 license 是
# `unfreeRedistributable`，来源是 GitHub 上的第三方镜像而不是 Apple 官方
# 分发渠道，重新引入等于把一份来源不明的系统字体打进系统 closure。
# 本仓现在改用开源、同为中国大陆 UI 优化过的字体组合（见 linux 列表），
# 不再引入 PingFang；macOS 上系统自带，无需打包。
{
  pkgs,
}:
let
  shared = with pkgs; [
    # ── 主 terminal font ────────────────────────────────────
    # JetBrainsMono + Nerd Font 图标，配合 Ghostty 使用。
    nerd-fonts.jetbrains-mono

    # ── 备选 terminal font ──────────────────────────────────
    nerd-fonts.fira-code

    # ── 中文黑体 ────────────────────────────────────────────
    # 霞鹜新晰黑（LXGW Neo XiHei）：LXGW WenKai 的姊妹项目，屏幕阅读优化。
    # family 名 = "LXGW Neo XiHei" / "霞鹜新晰黑"。
    lxgw-neoxihei
  ];

  linuxOnly = with pkgs; [
    # ── 西文 ────────────────────────────────────────────────
    source-serif-pro # family: "Source Serif Pro"
    source-sans-pro # family: "Source Sans Pro"
    inter-nerdfont
    liberation_ttf
    dejavu_fonts

    # ── 中文：思源系列（Adobe/Google 开源，SIL OFL）─────────
    # family 名见各包的 name table，这里是 fontconfig 默认链实际用到的：
    source-han-sans # "Source Han Sans SC/TC/HK"
    source-han-serif # "Source Han Serif SC/TC"
    source-han-mono # "Source Han Mono SC/TC"

    # ── 中文：屏幕阅读 ──────────────────────────────────────
    # 霞鹜文楷屏幕阅读版，family: "LXGW WenKai Screen"。
    lxgw-wenkai-screen

    # ── 等宽：中英 2:1 ──────────────────────────────────────
    # family: "Maple Mono NF CN"。
    maple-mono.NF-CN

    # ── Emoji ───────────────────────────────────────────────
    noto-fonts-color-emoji
  ];
in
{
  # 跨平台最小集（cross-platform subset）
  cross = shared;

  # NixOS 全量（Linux-only）
  linux = shared ++ linuxOnly;
}
