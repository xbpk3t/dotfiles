---
name: zzz
description: >
  个人 prompt 路由：/zzz <name> 对应 references/**/<name>.md（name 等于文件名 stem）。
  composite 在 frontmatter 声明 pipeline: [依赖 name]；父 agent 按 pipeline 串行起 sub-agent。
  stats 写入 ~/.claude/zzz-stats.json（counter）；3w3h=Teach，recall/mdscc=Test。
  未知 name 列出可用列表，不执行。
---

# /zzz — 个人 Prompt 路由

用户调用 `/zzz <name>` 时：

1. 确定 skill 目录（`<skill_dir>`）
2. 执行：`skx route --dir <skill_dir>/references <name>`
3. Read 脚本返回的 `.md` 绝对路径
4. 把该文件 body 当作指令执行；**不要总结或描述文件本身**

若 `skx route` 返回 `ERROR: unknown` 或 name 无法识别：列出可用 name，不再执行其它逻辑。

统计（counter）由 `skx route` 自动写入 `~/.claude/zzz-stats.json`（array 结构）；查看排行/降级建议用 `skx stats`。

---

## 通用执行契约

- `references/**/*.md` 是**指令文件**，不是资料；读取后按 body 执行。
- 不要给 prompt 文件加 H1 或执行契约 quote；契约只在本文件写一次。
- 结构 heading（H2/H3）英文；正文中文；Output 模板内部 heading 可以中文。
- 不要新增原文没有的 section（如 self-check）；原文有才保留。
- 输出统一用 `### Template`；不再有 `### Few-shot`；以字段表为契约的 prompt 可保留 `### Struct`。
- 一条规则只写一次；删 `What / Workflow / Constraints / Output` 之间的重复。
- 总字数 >3000 只 warning，不阻断。

---

## Role 执行规则

### `role: atom`

- **只**执行本文件 body（针对用户当前 topic / 输入）
- **不要**自行发明额外 pipeline 步骤
- 按该 atom 的 Output 契约交付

### `role: composite` — **frontmatter `pipeline` 非空就必须用 sub-agent**

**一条铁律：** pipeline 里每个 **本轮启用** 的 name，**必须**起一个 **独立 sub-agent**（**串行**：按 pipeline 顺序一个一个来）。
**禁止**父 agent 在同一上下文里「心算」跑完 brk / vs 等步骤，也禁止并行 fan-out。

#### 父 agent（编排者）职责

1. 读 composite 的 frontmatter `pipeline` + body 里的适用性规则
2. 按适用性规则判定每个 pipeline 步**启用**与否（例如：无竞品 → 跳过 vs；**用户未确认** → 跳过 analogy 等 consent 步）。**未启用 ≠ 忘了跑**：ledger 必须显式 `skipped: <name> — <原因>`，禁止静默省略。
3. 对每个 **启用** 的 pipeline 步，按序**逐个**起 sub-agent：
   - 解析路径：`skx route --dir <skill_dir>/references <step_name>`，再 Read 返回的 `.md`
   - 要求该 sub-agent **只**执行目标文件 body，且 topic/输入与父任务一致
   - **串行执行**（前一个完成后才起下一个）；后一步可引用前一步已并入的产物
4. **收齐 artifact：** 每个启用的步产出的 artifact，按 Output 契约并入最终产物
5. **仅在父 agent 做合并：** 写出 composite 的最终产物，**必须以各 step 的 artifact 为准**——不得与之矛盾，也不得默默丢掉已完成的步骤

#### Sub-agent 职责

- 只负责 **一个** pipeline 目标；不要重跑整个 composite
- 返回 **结构化 artifact**（定义表、mermaid+图注、对比表+YAML 等），不要空泛长文
- 若目标文件本身也是 `role: composite`：在 **该 sub-agent 内** 递归套用本规则（嵌套 pipeline → 再起 sub-agent）
  **例外：** 嵌套步是必须共享中间结果的 **纯格式变换** 时，在 **同一 sub-agent 内、主 body 之后串行** 执行（例：`vs` 做完对比后，在同一 agent 内再跑 `table2yml`，保证 YAML 与对比表一致）

#### 硬性约束

- **禁止：** 父 agent 未起对应 sub-agent（也未声明 skipped），却自行产出 breakdown / diagram / vs 等结果
- **跳过：** 父 agent 在 ledger 里明确写 `skipped: <name> — <原因>`，禁止伪造 artifact
- **正文里的 soft 链接**（如 repo 的「可参考 vs」）**不是** pipeline —— **不要**自动 fan-out；除非该 name 在 frontmatter `pipeline` 里且判定启用
- **串行：** pipeline 步按声明顺序逐个跑，禁止并行 fan-out
- **路由 / 统计：** 路径解析走 `skx route`（写入 counter）；sub-agent 使用 **同一** `skill_dir`

#### Step 返回形态（供父 agent 合并）

每个 pipeline sub-agent 结尾应有一段可识别的块，例如：

```text
## artifact
step: <name>
status: ok | skipped
... 该步具体输出 ...
```

#### 编排台账（pipeline ledger）— composite 强制

composite 交付时**必须**在末尾输出编排台账，对 `pipeline` 里**每个步逐一表态**：

```text
## pipeline ledger
enabled:
  - brk
skipped:
  - name: vs
    reason: 无竞品
merged:
  - brk → hti#breakdown
```

- 每个 pipeline 步**必须**落在 `enabled` / `skipped` / `merged` 之一，**禁止散文跳过**
- 启用判定看 body 的适用性规则；结构必需步（如 brk 的【breakdown】）要么跑 sub-agent、要么 merged 已有 artifact，**绝不静默缺**
- `skipped` 必须有 `reason`；`merged` 写清并入点（如 `hti#breakdown`）

---

## Frontmatter 约定（references 下各 prompt）

```yaml
role: atom | composite   # 必填
desc: <短说明>            # 可选
pipeline:                 # composite 必填且非空；atom 不得声明
  - <prompt stem>
```

路由名 = **文件名 stem**（`brk.md` → `brk`），不在 frontmatter 声明；残留 `name` 字段会被 `skx check` 报错。

H2/H3 结构约定见 `README.md`；`skx check` 校验 frontmatter、H1、pipeline、总字数 warning；warnings 不阻断。

## 配套文件

本 skill 目录下包含以下数据文件（由 `skx` 处理，通常无需手动操作）：

| 文件 | 用途 |
|------|------|
| `references/**/*.md` | prompt 的 source of truth |
| `SKILL.md` | 本文件；路由由 `skx route` 执行 |
