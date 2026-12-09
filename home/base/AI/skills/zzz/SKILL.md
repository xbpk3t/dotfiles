---
name: zzz
description: >
  个人 prompt 路由：/zzz <name> 执行 references/**/<name>.md；composite 按 pipeline
  串行起 sub-agent，父 agent 合并 artifact 并输出 ledger。未知 name 列出可用列表。
---

# /zzz — prompt router

## route

- `/zzz <name>` → `skx route --dir <skill_dir>/references <name>`；Read 返回的文件，执行 body。
- 未知 name → 列出可用 name，不猜、不执行其它逻辑。

## execute

### atom

直接按 body 执行。

### composite

- `pipeline` 是固定、串行的依赖列表。每个启用的 step 起一个独立 sub-agent
  （同一 skill_dir、同一 topic），前一个完成后再起下一个；禁止并行 fan-out。
- 适用性由 body 的规则判定；每个 step 必须落在 ledger 的
  `enabled` / `skipped: <reason>` / `merged: <where>` 之一。
- 父 agent 只做合并；不得与 step artifact 矛盾，不得静默丢步。
- 正文里的 soft link 不是 pipeline。

### step result

sub-agent 在结尾返回一个可合并的块：

```text
## artifact
step: <name>
status: ok | skipped
... 该步输出 ...
```

### ledger

composite 交付时在末尾输出：

```text
## pipeline ledger
enabled:
  - <name>
skipped:
  - name: <name>
    reason: <reason>
merged:
  - <name> → <where>
```

## contract

### frontmatter

- `role`: `atom` | `composite`（必填）。
- `desc`: 一行；只给 catalog 看。
- `pipeline`: composite 必填且非空；atom 不得声明。
- `internal: true`: 只能被 cross-ref，不参与路由；必须与 dot 文件名同时出现（`internal: true` ⇔ `.name.md`）。

### body

- H2 只允许 `task` → `rules` → `workflow` → `output`；`task` / `output` 必填，`rules` / `workflow` 可选。
- H2/H3 在 fenced code block 外必须是小写英文；不得含 CJK 或大写字母。
- H3 固定槽位：
  - `task`: `is`（必填）、`is not`、`input`
  - `rules`: `must`（`rules` 存在时必填）、`must not`
  - `workflow`: 小写动作名（不编号）；`verify` 只能作为最后一个
  - `output`: `template` 或 `struct`（二选一）；`hint` 只能作为最后一个
- `**gate:**` 行写在它所守卫的 `### <phase>` 内。
- `output` 在 `template` / `struct` 前有一行 `**交付：** <一句话>`。
- H1 禁止。
- 一条规则只写一次；reference 不复述本 contract。
- artifact 只留在对话里；除用户明确要求，不写工作区/仓库/data store。命令需要的临时文件可以用，但必须清理。
- `verify` 只用于多步/不可逆/安全任务；`hint` 只写跨 prompt 的下一步。
- body > 3000 字符只 warning，不阻断；runbook 可超，注明原因。

## authoring

见 `write-prpt.md`；产出后跑 `skx check`。

## stats

`skx route` 写 `~/.claude/zzz-stats.json`；`skx stats` 读取。
