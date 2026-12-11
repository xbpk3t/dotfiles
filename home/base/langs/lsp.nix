{
  config,
  lib,
  pkgs,
  ...
}:
let
  # 按语言分组，host 用 `groups` 选自己需要的。默认是全组（其他 host 行为不变），
  # 但显式设置过 groups 的 host（如小配额 PA）不会被以后新增的组悄悄拖大。
  groups = {
    go = [ pkgs.gopls ];
    rust = [
      pkgs.rust-analyzer
      # NOTE(size-gate): rustfmt 随 rust 工具链一起 deny（独占 ~1.5 GiB，
      # 见 .taskfile/nix/size-budgets.yaml）。需要格式化时用 devShell 里的。
    ];
    zig = [ pkgs.zls ];
    c = [ pkgs.clang-tools ];
    ts = [
      pkgs.typescript
      pkgs.typescript-language-server
    ];
    yaml = [ pkgs.yaml-language-server ];
    bash = [ pkgs.bash-language-server ];
    lua = [ pkgs.lua-language-server ];
    tex = [ pkgs.texlab ];
    markdown = [ pkgs.markdown-oxide ];
    toml = [ pkgs.taplo ];
    python = [
      pkgs.pyright
      pkgs.ruff
    ];
    api = [ pkgs.api-linter ];
    general = [
      pkgs.cookiecutter
      pkgs.dotenv-linter
    ];
  };

  cfg = config.modules.langs.lsp;

  enabledPkgs = lib.concatLists (
    lib.mapAttrsToList (name: ps: lib.optionals (builtins.elem name cfg.groups) ps) groups
  );
in
{
  options.modules.langs.lsp = with lib; {
    enable = mkEnableOption "Enable common LSP/toolchain packages";

    groups = mkOption {
      type = types.listOf (types.enum (builtins.attrNames groups));
      default = builtins.attrNames groups;
      description = ''
        LSP groups to install (${lib.concatStringsSep ", " (builtins.attrNames groups)}).
        Defaults to every group; set it explicitly on hosts that only need a few.
      '';
    };

    packages = mkOption {
      type = types.listOf types.package;
      default = [ ];
      description = "Extra LSP packages appended by other modules (nix-tools / tf / helm).";
    };
  };

  config = lib.mkIf cfg.enable {
    # list option 的 default 会被任何 definition 顶掉；把组内包也作为
    # definition 参与合并，nix-tools/tf/helm 等模块追加的 LSP 才不会
    # 悄悄替换掉整组。
    modules.langs.lsp.packages = lib.mkBefore enabledPkgs;

    home.packages = cfg.packages;
  };
}
