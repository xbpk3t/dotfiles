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
#
# ── 回送 agent：为什么只靠 `y` + 粘贴，不做自动推送 ──────────────────────
# tuicr 是纯“拉”模型：没有 hook、没有事件流（上游原话 "There is no push stream
# from tuicr to the agent."）。曾写过 `tcr` wrapper（`--stdout` 写文件 + `hc send`
# 推给终端）来模拟 herdr-nvim 的一步推送，2026-12-11 决定**撤掉**，理由：
#
#  1. 收益低。`y` 随时可用、不退出、直接进剪贴板（实测）；自动推送只是省一次
#     粘贴，却引入一个 wrapper、一个 hc 依赖、一个“找不到目标终端”的失败面。
#  2. 有硬坑。`--stdout` 只在 `:wq` / `ZZ` 时导出，`:q` / `:q!` 什么都不导
#     （实测四种退出方式）。而 tuicr 里 `:q` 是肌肉记忆，wrapper 会静默地
#     报“没有评论”。要绕过就得改用户习惯，或塞 `y` 进退出流程——都不值。
#  3. 不符合用法。tuicr 的主力场景是「看 diff + 写评论」，`y` 之后 agent 拿到的
#     是同一份 markdown，手动粘贴只多一次 ⌘V。
#
# 保留的只有 `[export]` 配置：把 intro 换成给 agent 的处理指令，让 `y` 出来的
# 文本自带“行号可能漂移”的提醒。协议说明在 zzz prompt：
#   home/base/AI/skills/zzz/references/tuicr.md（`/zzz tuicr`）
#
# 如果以后确实要自动推送：注意第 2 条（必须 `:wq` 语义），以及 `tuicr review
# list --repo .` 在子目录返回 `[]`（实测），agent 从子目录运行时会拿不到 slug。
#
# ── 边界：评论生命周期（决定要不要手动清空）───────────────────────────────
# 1. 评论是**追加**的，同 session 内不会覆盖（实测：line 2/3/4 三条并存）。
# 2. session slug 带 base commit：`repo@branch/<diff_source>/<HEAD>`。agent 只改
#    工作区、不提交 → slug 不变，评论继续叠加；agent **提交**了 → 新 slug、新
#    session，旧评论留在旧文件里（不是丢失，是“孤儿”）。
# 3. 行号**不会**随代码漂移重映射（实测：顶部插入 3 行后，评论仍锚在原行号，
#    content_hash 也不更新）。
#
# 因此 `y` 导出的是**全量**评论：第二轮会把第一轮已修完的意见再推一遍，而且
# 带着已经漂移的 file:line。手动方案下对应两条纪律：
#   - 每轮推完就 `:clearc`（清评论、保留 reviewed 标记），让下一轮只带新意见；
#   - 或者不追求“只推增量”，把漂移判断交给 agent（[export].intro 已写明）。
#
# 何时该改这个结论：当 local draft 引入 resolved/unresolved 生命周期，或导出/
# `--stdout` 支持只包含未解决评论时（目前 `lifecycle_state` 只有 `local_draft`，
# PR 模式才有 resolved 过滤）。**只修好行号重映射还不够**——全量重复推送的问题
# 仍然存在。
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

      # 导出正文（`y` / `:clip` / `--stdout` 共用，不影响 `:submit`）。
      # 默认 intro 是 "I reviewed your code and have the following comments..."，
      # 对 agent 来说只有“要改”的信息，没有“怎么改”的约束。换成处理指令后，
      # 手动粘贴（`y`）这条路上 agent 就能看到行号漂移的提醒。
      export = {
        intro = "逐条处理下列 file:line 意见。行号是评审时的行号，可能已随代码漂移；过时的条目说明原因并跳过，不要硬改。";
        # scope_line 留着：`Reviewing unstaged changes` 能告诉 agent 看的是哪一层 diff。
        legend = true;
      };

      # 评论分类：不配的话 `--type` / Tab 切类型都等于 none，导出的 markdown
      # 没有 [ISSUE] 之类的标签，agent 无法按严重程度排序。这些 id 也是
      # `tuicr review add --type` 的合法值（TUI 里 Tab 切换时用同一套）。
      # 上游对未知键只 warning，改之前对 docs/CONFIG.md。
      comment_types = [
        {
          id = "issue";
          definition = "blocking problem to fix first";
          color = "red";
        }
        {
          id = "suggestion";
          definition = "consider implementing, or say why not";
          color = "yellow";
        }
        {
          id = "note";
          definition = "answer or acknowledge";
          color = "blue";
        }
        {
          id = "praise";
          definition = "no action required";
          color = "green";
        }
      ];
    };
  };
}
