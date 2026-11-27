# Git 分支策略

- 主 checkout 只保留 main，不在主 checkout 创建或切换工作分支。
- 新工作一律用 `wt switch --create <branch>` 创建 worktree。
- 合并用 `wt merge`（rebase + remove worktree + 删除分支）或 `wtpr`。
- 需要直接 `git worktree add` 时，分支名按项目约定。
