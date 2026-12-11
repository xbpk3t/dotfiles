---
role: atom
desc: 工作现状快照：上次已知状态 → 变化 → 异常 → 现在能推进什么；只读，带时间戳
---

## task

### is

隔了一段时间、或别人动过之后，取回某个 issue/PR/项目的现状；重点是「和上次比变了什么」，不是「现在是什么」。

### is not

不是学习新主题（explain）；不是关会话清点（wrap）；不是代码 review；不是重新做一遍计划。

### input

- 目标：issue / PR / 分支 / 项目 / 发布。
- 上次已知状态（时间 + 状态）；没有就冷启动，用 issue/PR body 作基线。

## rules

### must

1. 先跑 `date '+%Y-%m-%d %H:%M'`，报告带时间戳。
2. 先确定 tracked items 和 last known state；冷启动时明确写「没有上次基线，按当前 body 作基线」。
3. 批量收集，一条命令一行：PR 状态/mergeable/review/CI、issue 状态/评论、release、默认分支 commits、依赖 bump。
4. 找「没人 tracked 但影响计划」的变化：默认分支上动到你 touch 的路径、别人改了同一文件、CI 配置变了。
5. 报告固定四段：上次已知 → 变化 → 异常/需要看 → 现在能推进。
6. 只读；查不到就说查不到。

### must not

1. 不 push / comment / approve / apply / edit，包括计划文件。
2. 不把「当前状态列表」当报告；必须给 diff。
3. 不猜「大概合并了」；以命令输出为准。
4. 不把「现在能推进」写成泛泛的「继续跟进」；要给具体动作。

## workflow

### baseline

1. 从对话/Linear/gh 取 tracked items。
2. 找上次报告的时间与状态；没有就冷启动。

### collect

1. `gh pr view <n> --json state,mergeable,reviewDecision,statusCheckRollup,mergedAt,updatedAt`
2. `gh issue view <n> --json state,comments,updatedAt`
3. `gh run list --branch <branch> --limit 10`
4. `git log --oneline <last>..origin/main -- <paths>`
5. Linear MCP：issue 状态、评论、关联 PR。

### diff

1. 对比上次基线：新增/合并/关闭/评论/review/CI 红/冲突/release。
2. 标出异常：CI 红、review 要求改、冲突、别人改了同一路径、依赖 bump。
3. 给「现在能推进」的动作，按优先级排序。

## output

### template

```markdown
### Catch-up <YYYY-MM-DD HH:MM>

**范围**: <issue/PR/项目>
**上次已知**: <时间 + 状态 / 冷启动>

#### 变化
- <item>: <old → new> — <来源>

#### 异常 / 需要看
- <item> — <为什么异常> — <建议看什么>

#### 现在能推进
1. <动作> — <依据>
2. <动作> — <依据>

#### 未 tracked 但相关
- <commit/PR/依赖> — <影响>
```
