---
role: atom
desc: 接收 tuicr 的评审意见（`y` 粘贴过来的 markdown），逐条落到 file:line；含行号漂移与评论生命周期的边界
---

## task

### is

把人在 tuicr 里写下、通过 `y` 复制粘贴过来的评审意见，当成一份带 `file:line` 的待办清单来执行。

### is not

不是让 agent 自己发起评审。tuicr 是 TUI，需要真实终端；agent 的 tool 环境起不来。
也不是 tuicr 使用教程；键位用 `?` 在 TUI 里查，CLI 用 `tuicr --help`。

### input

一段以 `## Local tuicr Comments` 为标志的 markdown，形如：

```markdown
逐条处理下列 file:line 意见。行号是评审时的行号，可能已随代码漂移；过时的条目说明原因并跳过，不要硬改。

## Local tuicr Comments

1. **[ISSUE]** `home/base/devops/tuicr.nix:22` - 这里应该……
2. `home/base/devops/tuicr.nix:77` - 算了，还是……
```

## rules

### must

1. 逐条处理。不要只挑一条，也不要把多条合并成一次模糊改动。
2. 先读**当前**文件确认那行是什么，再决定改法。`file:line` 是评审时快照。
3. 遇到明显已过时的条目（代码已改、行已不存在、问题已被其它改动解决），说明原因并跳过，不要硬改。
4. 类型标签只影响优先级：`[ISSUE]` 先修，`[SUGGESTION]` 可讨论，`[NOTE]` 回答即可，`[PRAISE]` 不用动。没标签时读正文自己判断。
5. 改完给一份逐条对照（哪条改了、哪条跳过、为什么）。

### must not

1. 不要反过来往同一个 tuicr session 里加自己的评论（`tuicr review add`）。那是 PR 评审或用户明确要求时才做的事。
2. 不要在评审期间 `git commit`。session slug 带 HEAD，提交会让下一轮评审换一个session，旧评论变成孤儿（见 hint）。
3. 不要凭行号盲改。行号漂移是常态，不是例外。

## workflow

### 1 解析

1. 按 `file:line` 提取条目；范围评论是 `file:start-end`。
2. 无 `file` 的条目是**整体评论**（review-level），按整份 diff 的层面理解。
3. 有 `## Session: <slug>` 时记下 slug，但**不要**用它去调 CLI（见 hint）。

### 2 校验锚点

**gate:** 每条都读过当前文件对应位置。

1. 读 `file` 的第 `line` 行附近（上下文 ±10 行）。
2. 若该处内容与评论描述不符 → 标记为“疑似漂移”，继续找评论真正指的位置
   （通常在附近几十行内，或被整体移动）。
3. 找不到 → 标记为“无法定位”，在最终对照里列出，不要猜。

### 3 执行

1. 按类型优先级处理；同一文件的多条合并成一次编辑，避免反复读写。
2. 每条改动都要能对应回一个条目号。

### 4 回报

用表格逐条对照：

| # | 位置 | 处理 |
|---|---|---|
| 1 | `path:line` | 已改：<一句话> |
| 2 | `path:line` | 跳过：代码已重构，问题不存在 |

## output

**交付：** 逐条对照表 + 实际改动摘要。

### hint

- **If:** 条目看起来已经修过了 → **Then:** 跳过并说明，不要重复改。
- **If:** 需要知道评论是否还在累积 → **Then:** 提醒用户：tuicr 的评论是**追加**的，`y` 导出的是**全量**。第二轮会把第一轮已修完的意见再推一遍。想只推增量，在 tuicr 里 `:clearc`（清评论、保留 reviewed 标记）。
- **If:** 用户问“能不能自动推回来” → **Then:** 说明现状：tuicr 没有 push 通道 （上游原话 "There is no push stream from tuicr to the agent."）。曾试过 `--stdout` + `hc send` 的 wrapper，已撤掉，因为 `--stdout` 只在 `:wq`/`ZZ` 时导出（`:q` 什么都不导），且 agent 在子目录里 `tuicr review list --repo .` 返回 `[]`。`y` + 粘贴只多一次 ⌘V。
- **If:** 需要拿到结构化评论（带 id、类型、行号字段）→ **Then:** 让用户先`:wq` 退出，再在仓库根跑 `tuicr review list --repo <仓库根>` 取 slug，然后`tuicr review comments --session <slug> --repo <仓库根>`。注意 `--repo` 必须是仓库根，子目录返回空。
- **If:** 用户在 PR 评审（`tuicr pr <n>`）→ **Then:** 那条路用 `:submit`，与本 prompt 无关。
