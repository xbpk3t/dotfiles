# tuicr：PR 式评审 agent 产出的 diff（Rust TUI，单静态二进制）。
#
# ── 为什么放 devops/ 而不是 AI/ ─────────────────────────────────────────────
# 按「操作对象」分目录比按「谁产出」分目录稳定：tuicr 处理的是 git/jj/hg 的
# diff，和同目录的 hunk.nix 是同一类；AI/ 放的是 agent 运行时、MCP 与 skill。
# 若按「跟 AI 相关」分，以后每个带 agent 集成的工具都要塞进 AI/，那个目录会
# 变成「带 agent 集成的工具」的杂物抽屉。
#
# ── 与 hunk 的分工（2026-12-07 决定：两个都留）────────────────────────────
#   hunk ：agent 会话里「随改随看」，评论通过 hunk-review skill 回送，需要 Node
#          与 skill 系统；配置面是 themes / agent_notes 那一套 TOML。
#   tuicr：提交前一次性完整评审；`--stdout` 走 shell 管道交给 agent，能把评审
#          直接推成 GitHub/GitLab 的 PR review，git / jj / hg 都支持。
# 两者重叠的是「看 diff + 写评论」，不重叠的是 tuicr 的 forge 推送与无 Node。
#
# ── 配置文件 ────────────────────────────────────────────────────
# 本仓 lock 的 nixpkgs 解析到 tuicr 0.30.0（已用 home.packages 实测）。
# tuicr 对 config.toml 的未知键只打 warning、不报错（等于静默不生效），所以
# 加新键前先对一下上游 docs/CONFIG.md；这里只写当前够用的最小集。
#
# `.tuicrignore` 是仓库级文件，不进 HM。
{
  config,
  editorMeta,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.modules.devops.tuicr;
in
{
  options.modules.devops.tuicr.enable =
    lib.mkEnableOption "tuicr (PR-style review of agent-generated diffs)";

  config = lib.mkIf cfg.enable {
    home.packages = [ pkgs.tuicr ];

    # 结构化 nix → TOML（同 hunk.nix）。
    # editor 显式给：tuicr 内置默认是 nvim，而本仓编辑器由 globals.identity.editor
    # 决定（当前 hx），不写会让 `e` / `:edit` 打不开。
    xdg.configFile."tuicr/config.toml".source = (pkgs.formats.toml { }).generate "tuicr-config.toml" {
      theme = "catppuccin-mocha";
      diff_view = "side-by-side";
      ignore_whitespace = false;
      editor = editorMeta.command;
      leader = ";";
    };
  };
}
