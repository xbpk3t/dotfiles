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

    formatters.enable = lib.mkEnableOption "formatters (taplo / kdlfmt / ruff / miller)" // {
      default = true;
    };

    linters.enable = lib.mkEnableOption "linters (typos / yamllint)" // {
      default = true;
    };
  };

  config = lib.mkIf cfg.enable {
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

        # terraform: installed via home/base/devops/tf.nix
        # hclfmt:    included in terraform package

        ruff

        miller
      ]
      ++ lib.optionals cfg.linters.enable [
        # tags(desc): 代码质量 > 拼写检查 > Lint
        typos
        # tags(desc): 代码质量 > YAML规范 > Lint
        yamllint
      ];

    # Deploy linter configs globally from .github/linters/
    home.file.".config/linters" = {
      source = mylib.relativeToRoot ".github/linters";
      recursive = true;
    };
  };
}
