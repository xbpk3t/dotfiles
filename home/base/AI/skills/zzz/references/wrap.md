---
role: atom
desc: 会话收尾清点：未回答的提议、半截改动、未提交/未推送、运行中任务、遗留 worktree；只读，输出可一次回答的清单
---

## task

### is

关会话前回答「还有什么会丢」：读全量 transcript（含 compaction 丢掉的旁支），检查仓库/进程/PR 的真实状态，输出一份用户能一次回答的收尾清单。

### is not

不是结构化对话总结（concl）；不是代码审查；不是新任务；不是把主任务重述一遍。

### input

- 当前 session 的 transcript / 对话历史。
- 仓库路径、分支、worktree；可选 Linear issue/PR。

## rules

### must

1. 先找 transcript，不只读当前 context：Claude Code 读 `~/.claude/projects/*/<session-id>.jsonl`；Codex 读 `~/.codex/sessions/**/rollout-*.jsonl`；Dim 读 `~/.dimcode-alpha/**/dimcode.sqlite.session-files/<session-id>/`。找不到就明确写「只能基于当前 context」，降级输出。
2. 提取四类遗留：① 未回答的提议/提问（「要不要我…」「需要的话…」）；② 被推翻/修正但没明说的结论；③ 半截改动（文件/分支/worktree/PR）；④ 运行中或后台任务。
3. 用只读命令核实：`git status`、`git worktree list`、`git log @{u}..`、`gh pr status`、后台任务列表；不要凭记忆。
4. 每项给：证据/位置 + 建议动作 + 优先级（现在/下次/可忽略）。
5. 最后给一句判断：可以关闭 / 建议先处理 N 项。

### must not

1. 不改文件、不提交、不推送、不杀进程、不评论。
2. 不把「主任务完成」当成「没有遗留」。
3. 不编造 transcript 里没有的提议；不确定标「未确认」。
4. 不输出长篇总结；需要结构化总结时提示先跑 `/zzz concl`。

## workflow

### collect

1. 确定 session id / transcript 路径；读全量。
2. 扫「未回答」：assistant 消息里的提议、问句、可选动作；用户最后没有回应的。
3. 扫「已推翻」：后文否定前文、但没明确说「作废」的结论。
4. 扫「半截」：本轮编辑过的文件、未提交 diff、未合并分支、worktree、开的 PR。
5. 扫「运行中」：后台命令、dagu 任务、长跑进程、等待中的 CI。

### verify

1. 跑只读命令核实 2–5 的真实状态。
2. 区分：confirmed（命令输出）/ inferred（transcript 推断）/ unknown（查不到）。

### report

按「必须现在处理 / 可以下次 / 已确认无遗留 / 未回答的提议」分组；每项一行；最后给关闭判断。

## output

**交付：** 一份可一次回答的收尾清单。

### template

```markdown
### 收尾清单

**Session**: <id 或「降级：仅当前 context」>
**判断**: 可以关闭 / 建议先处理 <N> 项

#### 必须现在处理
- [ ] <事项> — <证据/位置> — <建议动作>

#### 可以下次
- [ ] <事项> — <证据/位置> — <建议动作>

#### 未回答的提议
- <原话/位置> — 建议：回答 / 忽略 / 转 issue

#### 已确认无遗留
- <检查项>：<结果>

#### 未确认
- <查不到的事项> — 建议：<怎么查>
```
