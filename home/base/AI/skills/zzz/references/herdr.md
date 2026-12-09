---
role: atom
desc: 用 herdr-core 的 hc 把任务 publish 给其他 agent（claude/codex 等）；只派发不回收
---

## task

### is

当本会话决定把子任务委派给 herdr-core 中另一个 agent 时，用 hc 完成选模板/启动 agent/确认发布 的委派流程，确认已发布。

### is not

不是自动化脚本/调度框架。

### input

- 子任务、目标机器/终端、可选模板。

## rules

### must

1. 实际执行 hc CLI，不要只把委派意图 echo 出来。
2. agent 必须用 `--bg` 启动，并确认 `first_message.sent`。

### must not

1. 不要回收/等待最终结果；需要时另行 `hc wait <t>` / `hc read <t>`。

## workflow

### choose template

1. 先看 `hc templates`；有 reviewer/simplifier/implementer 等现成角色就优先用；没有就启动普通交互式 agent。

### delegate

**gate:** 目标机器/终端可达。先 `hc machine ls` 确认机器已添加；远程 agent 用 `--on <machine>` 启动，终端地址记为 `<machine>/<t>`。

1. 确认子任务有明确交付物、可独立执行；给每个 agent 唯一 `--name` 和精确 scope。
2. 启动：`hc run --bg --name <name> --cwd <dir> [--on <machine>] <template> '<任务>'`；无模板时用 `hc run --bg --name <name> --cwd <dir> [--on <machine>] <agent> '<任务>'`。
3. 确认发布：`hc get <t>` 看 `first_message.sent`；若为 false，先 `hc read <t>` 处理 trust dialog/readiness，再 `hc send <t> '<任务>'`，不要盲目重发。
4. 句柄用终端地址 `<t>`（远程形如 `machine/t7`）；把它记进交付信息。
5. 失败先 `hc get <t>` / `hc read <t>` 查状态，再定向处理，不整链盲试。

### verify

- [ ] 实际执行了 hc（非字面转述）？
- [ ] 用了 `--bg`，并确认 `first_message.sent`？
- [ ] 没有越界去 read/回收最终结果？

## output

**交付：** 委派确认（agent/template + 任务摘要 + 终端地址）。

### struct

| key | val |
|-----|-----|
| 委派确认 | agent/template + 任务摘要 + 终端地址（`t7` 或 `machine/t7`） |

### hint

- **If:** 之后需要子 agent 的产出 → **Then:** 另行 `hc wait <t>` / `hc read <t>`；本 prompt 只管 publish。
- **If:** 需要完整命令面 → **Then:** 读 `hc --skill`（herdr-core 官方 manual）。
