---
role: atom
desc: 用 herdr-core 的 hc 把任务 publish 给其他 agent（claude/codex 等）；只派发不回收
---

## What

### Is

当本会话决定把子任务委派给 herdr-core 中另一个 agent 时，用 hc 完成
选模板/启动 agent/确认发布 的委派流程，确认已发布。

### Is not

不是旧 herdr TUI 的 pane/agent 命令（TUI 已移除）。
不是自动化脚本/调度框架。

## Gates

### Gate 1

**Q:** 目标机器/终端是否可达？
   **Fail:** 先 `hc machine ls` 确认机器已添加；远程 agent 用 `--on <machine>` 启动，终端地址记为 `<machine>/<t>`。

## Constraints

### Must

1. 实际执行 hc CLI，不要只把委派意图 echo 出来。

### Must not

1. 不要回收/等待最终结果；需要时另行 `hc wait <t>` / `hc read <t>`。

## Workflow

### Choose Template

1. 先看 `hc templates`；有 reviewer/simplifier/implementer 等现成角色就优先用；没有就启动普通交互式 agent。

### Delegate (publish)

1. 确认子任务有明确交付物、可独立执行；给每个 agent 一个唯一 `--name` 和精确 scope。
2. 启动：`hc run --bg --name <name> --cwd <dir> [--on <machine>] <template> '<任务>'`；无模板时用 `hc run --bg --name <name> --cwd <dir> [--on <machine>] <agent> '<任务>'`。
3. agent 必须用 `--bg` 启动；不要用无 `--bg` 的 `hc run`，否则整个屏幕会流进当前输出。
4. 确认发布：`hc get <t>` 看 `first_message.sent`；若为 false，先 `hc read <t>` 处理 trust dialog/readiness，再 `hc send <t> '<任务>'`，不要盲目重发。
5. 句柄用终端地址 `<t>`（远程形如 `machine/t7`）；把它记进交付信息。
6. 失败先 `hc get <t>` / `hc read <t>` 查状态，再定向处理，不整链盲试。

## Output

### Struct

| Key | Val |
|-----|-----|
| 委派确认 | agent/template + 任务摘要 + 终端地址（`t7` 或 `machine/t7`） |

## Self-check

- [ ] 实际执行了 hc（非字面转述）？
- [ ] 用了 `--bg`，并确认 `first_message.sent`？
- [ ] 没有越界去 read/回收最终结果？

## Hint

- **If:** 之后需要子 agent 的产出 → **Then:** 另行 `hc wait <t>` / `hc read <t>`；本 prpt 只管 publish。
- **If:** 需要完整命令面 → **Then:** 读 `hc --skill`（herdr-core 官方 manual），不要套用旧 herdr TUI 命令。
