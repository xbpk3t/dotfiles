# zsh 本体：启动选项、补全顺序、历史、别名、键位。
#
# 顺序锚点（全局 mkOrder，跨文件仍生效）：
#   completionInit / compinit ≈570 → carapace 600 → fzf-tab 650 → autosuggestions 700
# 改这里之前先读 initContent 里的注释；fzf-tab 必须在 compinit 之后、
# autosuggestions 之前，所以它不走 programs.zsh.plugins（那个 source 位点更晚）。
{
  lib,
  pkgs,
  config,
  editorMeta,
  ...
}:
{
  # zsh 自己的补全数据源（跟 zsh 绑定，换 shell 要换）。
  home.packages = with pkgs; [
    zsh-completions
    carapace
  ];

  programs.zsh = {
    enable = true;
    # 固定 legacy 行为，避免 HM 将来默认切到 XDG 路径导致行为变化。
    # 如后续要迁移，可改成 "${config.xdg.configHome}/zsh" 并同步迁移历史/插件文件。
    dotDir = config.home.homeDirectory;
    # 自动纠错
    autocd = true;

    enableCompletion = true;
    # 终端和颜色集成
    enableVteIntegration = true;
    # hm没有该配置，暂存
    # enableLsColors = true;

    # 历史管理优化
    # hm没有该配置，暂存
    # histFile = "$HOME/.zsh_history";

    # 覆盖 HM 默认 `compinit`：无 -C 时每次交互启动会重写 ~/.zcompdump（本机实测 ~300ms+）。
    # -C 跳过 security check 并复用 dump；fpath 大变后若不生效：rm ~/.zcompdump && exec zsh
    # 顺序锚点：completionInit/compinit ≈ 570 → carapace 600 → fzf-tab 650 → autosuggestions 700
    # zstyle 无一等 option；社区主流写在 completionInit（compinit 前），见
    # AmamiyaMion/flake homeModules/shells.nix、Frost-Phoenix modules/home/zsh/zsh.nix
    completionInit = ''
      # 不区分大小写 + 子串匹配（前缀 → 右锚定 → 左右放开）
      zstyle ':completion:*' matcher-list 'm:{a-z}={A-Z}' 'r:|=*' 'l:|=* r:|=*'
      # 补全缓存（_store_cache 会 mkdir -p，无需预建目录）
      zstyle ':completion:*' use-cache on
      zstyle ':completion:*' cache-path "${config.home.homeDirectory}/.zsh/cache"
      # Tab 菜单选择（fzf-tab 接管后影响变小，保留作无 fzf-tab 时的回退）
      zstyle ':completion:*' menu select

      autoload -Uz compinit
      compinit -C -d "${config.home.homeDirectory}/.zcompdump"
    '';

    # 为命令行着色（合法命令绿色、未知命令红色等）
    syntaxHighlighting = {
      enable = true;
      styles = {
        # 未知命令 -> 红色；其余采用默认主题
        "unknown-token" = "fg=red,bold";
      };
    };

    # 命令行自动补全/联想（zsh-autosuggestions）
    # 相较 modules 缺少 async
    autosuggestion = {
      enable = true;
      # HM schema 只允许内置三种：history | completion | match_prev_cmd
      # （types.enum，不能写 "atuin"，否则 eval 直接挂）
      # https://github.com/nix-community/home-manager/blob/master/modules/programs/zsh/default.nix
      #
      # atuin 侧：`atuin init zsh` 会注册 _zsh_autosuggest_strategy_atuin，
      # 并自动把 "atuin" 插到 ZSH_AUTOSUGGEST_STRATEGY 最前面：
      #   已有 strategy → ("atuin" $existing...)
      #   未设 strategy → ("atuin")
      # 见 https://github.com/atuinsh/atuin/blob/main/crates/atuin/src/shell/atuin.zsh
      # 所以这里只写 history 作 fallback；最终运行时是 atuin → history。
      # 若想更激进可再加 "completion"。
      strategy = [
        "history"
      ];
      # 低调暗灰，避免喧宾夺主（原 fg=cyans 非法色名）
      highlight = "fg=8";
    };

    # 结构化 zsh 选项配置
    # 文件历史：接受 HM history 默认 share_history（勿再设 append_history，会被 NO_APPEND_HISTORY 盖掉）
    # 历史搜索以 atuin 为准；hist_ignore_* 由下方 history 块处理
    setOptions = [
      "hist_verify" # 历史展开时先验证
      "hist_no_store" # 不存储 history 命令本身

      # 便利性（autocd 已由 programs.zsh.autocd 开启，不在此重复 auto_cd）
      "correct" # 自动纠正命令拼写错误
      "cdable_vars" # 允许 cd 到变量名
      "check_jobs" # 退出时检查后台任务
      "no_case_glob" # 处理忽略大小写的通配符
      "extended_glob" # 启用扩展通配符
      "nomatch" # 如果通配符没有匹配，报错
      "notify" # 立即报告后台任务状态
      "pushd_ignore_dups" # 忽略 pushd 重复目录
      "pushd_silent" # 静默 pushd
      "auto_pushd" # 自动 pushd
    ];

    # !!! 注意把 shellAliases 放到hm里（来复用），而非放到 modules里
    shellAliases = {
      # 目录导航
      # zsh 支持 "-" 作为别名，直接使用
      "-" = "cd -";
      "..." = "../..";
      "...." = "../../..";
      "....." = "../../../..";
      "......" = "../../../../..";
      # zsh 支持数字历史导航
      "-1" = "cd -1";
      "-2" = "cd -2";
      "-3" = "cd -3";
      "-4" = "cd -4";
      "-5" = "cd -5";

      # 权限和基础命令
      "_" = "sudo ";
      "c" = "clear";

      # 现代工具替代
      "cat" = "bat";
      "find" = "fd --hidden"; # 使用 fd 替代 find，显示隐藏文件
      "grep" = "rg";

      # 文件操作
      # 覆盖 eza enableZshIntegration 的 mkDefault ll='eza -l'（要 -la）
      # ls 交给 eza 集成；不再用 /bin/ls（NixOS 没有该路径）。
      ll = "eza -la";

      "md" = "mkdir -p";
      "rd" = "rmdir";

      # 编辑器
      "vim" = "LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8 ${editorMeta.command}";

      #    # 搜索时包含隐藏文件
      #    rgh = "rg --hidden";
      #    # 只搜索文件名
      #    rgf = "rg --files | rg";
      #    # 搜索并显示上下文
      #    rgc = "rg -C 3";
      #    # 搜索特定文件类型
      #    rgjs = "rg -t js";
      #    rggo = "rg -t go";
      #    rgpy = "rg -t py";
      #    rgmd = "rg -t md";
      #    # 统计匹配数
      #    rgcount = "rg -c";
      #    # 只显示匹配的文件名
      #    rgfiles = "rg -l";
      ps = "procs";

      # rg跟grep本身不兼容，所以不要写alias，否则每次用grep都要用 \grep
      # grep = "ripgrep";

      # TUI tool aliases
      t = "btop";
      # yazi 是可选模块（modules.devops.yazi），不是所有 host 都 import 它
      # （standalone HM 的 curated 组合可能没有）。用 config.modules.devops.yazi
      # 会在未导入该模块的 host 上报 attribute missing，所以按「包是否在
      # home.packages 里」判断，不引用 option。
      yz = lib.mkIf (lib.any (p: (p.pname or p.name or "") == "yazi") config.home.packages) "yazi";
      lg = "lazygit";
      v = "${editorMeta.command} .";
    };

    # 启用后 HM 会设 SHARE_HISTORY 等；与 setOptions 对齐，搜索侧用 atuin
    history = {
      size = 10000;
      save = 10000;
      ignoreDups = true;
      ignoreSpace = true;
    };

    # 使用新的 initContent 替代 deprecated 的 initExtraBeforeCompInit 和 initExtra
    # zstyle 已迁到 completionInit；此处只放无法 alias / 无法 writeShellScript 的 shell 函数等。
    initContent = lib.mkMerge [
      # mkcd 必须是 shell 函数：若做成 writeShellScriptBin，cd 只影响子进程，进不了当前 shell。
      # HM 无 programs.zsh.functions 一等 option，只能塞 initContent。
      (lib.mkOrder 550 ''
        # mkcd：创建目录并进入（纯 alias 无法带参 mkdir+cd；md=mkdir -p 见 shellAliases）
        mkcd() {
          if [[ $# -eq 0 ]]; then
            echo "Usage: mkcd <directory>"
            return 1
          fi
          mkdir -p "$1" && cd "$1" || return
        }
      '')

      # fzf-tab
      # fzf-tab 必须放在 compinit 之后、autosuggestions 之前。
      #  - compinit 在 programs.zsh.completionInit 阶段执行
      #  - autosuggestions 会在更后面 wrap ZLE widgets
      #  - programs.zsh.plugins 的 source 位点比 autosuggestions 更晚
      #  而 fzf-tab 要求位于 compinit 之后、autosuggestions 之前，所以这里不用 programs.zsh.plugins，
      #  改为手动插入一个有序的 initContent 片段。
      # Home Manager 当前顺序里：
      # - completionInit / compinit: 570
      # - autosuggestions: 700
      # 因此这里显式卡在中间，避免被 programs.zsh.plugins 的更晚 source 顺序破坏。
      #
      # carapace: 多 shell 补全引擎，增强 zsh tab 补全数据源
      (lib.mkOrder 600 ''
        source <(${pkgs.carapace}/bin/carapace _carapace zsh)
      '')

      (lib.mkOrder 650 ''
        source ${pkgs.zsh-fzf-tab}/share/fzf-tab/fzf-tab.plugin.zsh
      '')
    ];

    # zsh 退出时执行的命令
    logoutExtra = ''
      # 清理临时文件或执行其他清理操作
      # 目前保持空白以最大化性能
    '';

    # PATH 设置由 home.sessionPath 统一管理（见上方 home 层级配置）
    # 之前因 home-manager #2991（zsh 中 home.sessionPath 被系统 PATH 覆盖）而在此手动设置
    # 该 bug 已由 PR #9356 修复（2026-06-02 合并），故改用 home.sessionPath
  };
}
