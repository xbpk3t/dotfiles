# home/core/os：核心层的 os 域（归属 data/gh 的 os 目录）。
#
# 目录名为什么叫 os 而不是 shell：分类必须和 data/gh/<tag>/ 一一对应，
# shell 不是 data/gh 的顶层域（它是 os 下的一个 type），所以目录名跟 os 走。
#
# 内含两个不相干的部分：
#   - 交互式 shell 层（本文件 + atuin/fzf/nushell/starship/zsh）
#   - stray-bins 漂移检测（stray-bins.nix：扫 ~/.local/bin 的缺口）
#
# 交互式 shell 层的边界（防 bias）：只放「只在交互式 shell 会话里成立」的配置：
#   - shell 本体：zsh / nushell / bash（各一个文件）
#   - 启动与补全集成：atuin / starship / fzf
#   - 被 shell alias 绑定的工具：bat(=cat) / eza(=ls) / fd(=find) / ripgrep(=grep) / zoxide(=cd)
#     （alias 在 zsh.nix 里，工具和 alias 是同一件事的两半，不要拆开看）
#
# 不放：
#   - 系统面向的 CLI（gpg / disk / ssh / 网络工具）→ home/base/os
#   - 编辑器（helix / zed）→ home/base/devops、home/base/desktop
#   - 终端模拟器（ghostty）→ home/base/desktop
#
# 目录名不绑实现：换 fish 就在本目录加 fish.nix，不要改目录名。
#
# 本文件 = 这一层的默认内容：扫描子模块 + 与具体 shell 无关的基座（bash 开关、
# sessionPath、sessionVariables）+ 被 alias 绑定的那批 CLI 工具。
{
  mylib,
  lib,
  pkgs,
  config,
  ...
}:
{
  imports = mylib.scanPaths ./.;

  home = {
    # 环境变量
    # Note: Dynamic variables (those using command substitution) are set in zsh initContent
    # PATH 使用 home.sessionPath（由 zsh 模块在 .zprofile 中加载，避免系统 PATH 覆盖问题）
    # 参考 home-manager PR #9356（已合并，修复了 #2991）
    sessionPath = [
      # HM 用户 profile bin：非 NixOS 机器（sm 轨）上系统 PATH 不含 ~/.nix-profile/bin，
      # 不加则 HM 装的工具（fzf/zsh 插件等）登录后不可用（Phase 8 真机坑）。
      "$HOME/.nix-profile/bin"
      "$HOME/go/bin"
      "$HOME/.bun/bin"
      # [2026-05-16] pnpm >= 11 的 global-bin-dir 默认为 $PNPM_HOME/bin
      "$PNPM_HOME/bin"
    ];

    sessionVariables = {
      # 通用配置
      # EDITOR = editorMeta.command;
      # BROWSER = "chromium-browser";
      PNPM_HOME = "$HOME/.local/share/pnpm";

      # Locale（单源在 sessionVariables；不在交互 zsh 片段里 export）
      LANG = "en_US.UTF-8";
      LC_CTYPE = "en_US.UTF-8";
      LC_COLLATE = "C"; # Avoids locale lookup errors
    }
    // (lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
      WINEPREFIX = config.xdg.dataHome + "/wine";
      LESSHISTFILE = config.xdg.cacheHome + "/less/history";
      LESSKEY = config.xdg.configHome + "/less/lesskey";
      DELTA_PAGER = "less -R";
    })
    // (lib.optionalAttrs pkgs.stdenv.hostPlatform.isDarwin {
      # 用来抑制 macOS 终端中显示的 "The default interactive shell is now zsh"
      BASH_SILENCE_DEPRECATION_WARNING = "1";
    });
  };

  programs = {
    bash = {
      enable = true;
    };

    # A cat(1) clone with syntax highlighting and Git integration
    bat = {
      enable = true;
      # bat-extras 里真正用得上的两个：
      #   batdiff —— 临时比两个任意文件（带 bat 高亮/side-by-side）；
      #              与 delta 分工不同，delta 管 `git diff` 的 pager。
      #   batman  —— man page 用 bat 渲染。
      # 跳过 batgrep（参数透传不如 `rg -p`，多一层包装只会分裂 muscle memory）
      # 与 batwatch（场景用不到）。
      # 注意：extraPackages 是塞进 home.packages，不是塞进 bat 自己的 wrapper，
      # 所以 batdiff / batman 会作为独立命令出现在 PATH 里。
      extraPackages = with pkgs.bat-extras; [
        batdiff
        # batman
      ];

      # config = {
      #   # map-syntax = [
      #   #   "*.jenkinsfile:Groovy"
      #   #   "*.props:Java Properties"
      #   # ];
      #   pager = "less -FR";
      #   theme = "TwoDark";
      # };
    };

    # Better ls and lsd
    eza = {
      enable = true;
      enableZshIntegration = true;
      git = true;

      icons = "auto";

      extraOptions = [
        "--group-directories-first"
        "--no-quotes"
        "--header" # Show header row
        "--icons=always"
        # "--time-style=long-iso" # ISO 8601 extended format for time
        "--classify" # append indicator (/, *, =, @, |)
        "--hyperlink" # make paths clickable in some terminals
      ];
    };
    # Better find
    fd = {
      enable = true;
      hidden = true;
      ignores = [
        ".git/"
        "node_modules/"
      ];
    };
    # Better grep
    # 注意rg并不兼容grep（本身的用法），所以不推荐直接把grep作为rg的alias使用（否则每次都要 \grep 才能使用grep命令，很容易混淆用法）
    # 不兼容的几点：
    # - 是否递归：rg默认递归，而grep则需要 -r 才能递归查找
    # - 忽略规则：rg默认会忽略dotfiles (.git, .github, ...) 而grep不会忽略这些文件
    # - 输出格式、排序、并行：rg会并行查找，所以最终输出格式与实际文件排序无关
    # - 正则语法与选项兼容度：二者的regex引擎不同。rg默认用 Rust regex，引擎特性跟 grep 不同。而grep则默认 POSIX BRE/ERE 作为regex引擎。
    ripgrep = {
      enable = true;

      # 配置参数
      arguments = [
        # 智能大小写匹配
        "--smart-case"
        # 显示行号
        "--line-number"
        # 显示列号
        "--column"
        # 不显示标题
        "--no-heading"
        # 颜色输出
        "--color=always"
        # 最大列宽（避免过长行）
        "--max-columns=300"
        # 用来 conjunction with --max-columns, 即使超出也preview前面的部分
        "--max-columns-preview"
        # 最大文件大小（避免二进制文件）
        "--max-filesize=10M"
      ];
    };
    # ripgrep-all（rga）：rg 的适配器层，能搜 PDF / docx / 压缩包内部。
    # 独立命令，不替换 rg；docs 项目里大量 md + pdf 时用得上。
    ripgrep-all = {
      enable = true;
      custom_adapters = [ ];
    };
    # zoxide会记录哪些command的path? 只要你用 cd、z、zi、pushd、popd 等改变目录的命令，zoxide 都会自动记录 —— 不需要你手动 zoxide add
    # zoxide的rank怎么计算? 可以理解为LRU机制（访问频率、最近访问时间。除此之外还有 path深度）

    # zoxide query --list | head -10
    # zi # 内置了fzf
    zoxide = {
      enable = true;
      enableZshIntegration = true;
      options = [
        # zoxide 默认就是用 z 作为 alias，添加参数则使用cd作为alias
        # "--cmd cd"
      ];
    };
    # 快速 tldr 客户端
    #    tealdeer = {
    #      enable = lib.mkDefault false;
    #      enableAutoUpdates = false;
    #    };
  };
}
