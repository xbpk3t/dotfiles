{
  pkgs,
  mylib,
  lib,
  config,
  ...
}:
let
  cfg = config.modules.langs.treefmt;
in
{
  # 分组开关：默认全开，保持其他 host 的现状；小配额 host 可按组裁剪。
  options.modules.langs.treefmt = {
    enable = lib.mkEnableOption "treefmt + linters/formatters";

    # .github/linters/treefmt.toml 声明的 formatter 必须真实存在，否则
    # treefmt 在匹配到对应文件时会报 "command not found"。stylua 也在这里
    # 安装（它只被 treefmt 消费，不再跟着 lua 语言组走）。
    formatters.enable =
      lib.mkEnableOption "formatters declared in treefmt.toml (taplo / kdlfmt / stylua)"
      // {
        default = true;
      };

    linters.enable = lib.mkEnableOption "linters (typos / yamllint)" // {
      default = true;
    };
  };

  config = lib.mkIf cfg.enable {
    # formatters.enable = false 会让已部署的 treefmt.toml 指向不存在的命令；
    # 真不想装时请同时关掉 treefmt.enable，而不是只关这一组。
    assertions = [
      {
        assertion = cfg.formatters.enable;
        message = "modules.langs.treefmt.formatters.enable = false 时 treefmt.toml 的 taplo/kdlfmt/stylua 会缺失；请同时关闭 modules.langs.treefmt.enable，或保持 formatters 开启。";
      }
    ];

    home.packages =
      with pkgs;
      [
        # ── Hook runner / meta formatter ─────────────────────────
        treefmt
      ]
      ++ lib.optionals cfg.formatters.enable [
        # ── Formatters (used by treefmt) ───────────────────────────
        taplo
        # kdlfmt 的 pre-commit 仍然需要bin才能使用
        # tags(desc): 代码质量 > 格式化 > KDL
        kdlfmt
        # treefmt.toml 的 [formatter.stylua] 需要它；原先挂在 lua 组下，
        # 关 basePackages 时会和 treefmt 脱节。
        stylua

        # treefmt.toml 还声明了 nixfmt / tofu / terramate / shfmt。
        # 桌面 host 会由 precommitTools / nix-tools / tf 再装一遍，但 HM buildEnv
        # 会按 store path 去重；hm-lightvela 这类只开 treefmt 的 host 不会
        # 再缺 formatter。声明即依赖，和 lib/precommit-tools.nix 的口径一致。
        nixfmt
        opentofu # command = "tofu"
        terramate
        shfmt
      ]
      ++ lib.optionals cfg.linters.enable [
        # tags(desc): 代码质量 > 拼写检查 > Lint
        typos
        # tags(desc): 代码质量 > YAML规范 > Lint
        yamllint
      ];
    # ruff 由 modules.langs.lsp 的 python 组 / pre-commit 工具集安装，
    # miller 由 modules.langs.basePackages.miller 安装；它们不是 treefmt.toml
    # 的 formatter，放在这里只会制造重复来源。

    # Deploy linter configs globally from .github/linters/
    home.file.".config/linters" = {
      source = mylib.relativeToRoot ".github/linters";
      recursive = true;
    };
  };
}
