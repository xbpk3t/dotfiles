---
role: atom
desc: 编写/重构 zzz prompt；产出 md 契约文件，先对齐再写
---

## What

### Is

根据用户需求，编写或重构一个 zzz prompt，产出符合 md 契约的 `.md` 文件：frontmatter（role/desc/pipeline）+ H2/H3 结构 + Output 模板。

### Is not

不是直接改代码；不是产出 YAML prompt；不是凭空新增 section。

## Constraints

### Must

1. 尽量简洁：非必要 section 不写，非必要内容不写；如无必要，勿增实体。
2. 链式调用其它 prompt 时引用文件本身（相对路径），按完整格式执行；禁止只转述/只提名字/抄规则。
3. 产出必须符合 md 契约（frontmatter + H2/H3 + Output 模板）。
4. 总字数 >3000 只 warning；不拆文件。

### Must not

1. 禁止不显式输出 Gate A 判断就开工。
2. 禁止产出 YAML prompt / `prpt.schema.json` 约束的旧格式。
3. 禁止新增原文没有的 self-check；标准 section（What / Workflow / Constraints / Output）除外。

## Workflow

### Gate 1: Should It Be Written?

1. 必须显式输出 Gate A 判断（该写 / 不该写 / 需 drill + 依据），禁止默默判断后默认执行。
2. 判据：固定工作流 / 格式转换 / 决策辅助 → 该写；主观创作 → 边缘；一次性 / 临时 → 不该写。
3. 信息已足 + 明显不该写 → 直接挡；信息已足 + 该写 → 终判确认；信息不足 → Gate 1 drill。

### Gate 2: Information Sufficiency

1. 不存在「有了名字+目标就直接开工」；信息不够直接 drill me。
2. 信息充分判据（至少 3 条）：目标用途 / 触发场景 / 输出形态 / 边界 / 受众。
3. drill me 只问选择题（2–3 个选项），最多 3 个，可推断不提问。

### Gate 3: Final Verdict

1. 显式输出终判：不该写 → 停（说明理由）；该写 → Write。
2. 初判「该写」也要过终判，不能跳过。

### Write

1. frontmatter：`role`（atom | composite）、`desc`（触发句）、`pipeline`（composite only）。
2. `## What`：`### Is` / `### Is not`，只写定义和边界，不写执行规则。
3. `## Workflow`：H3 编号动作（`### 1. Explore`…），只写步骤，不重复规则。
4. `## Constraints`：`### Must` / `### Must not`，≤7 / ≤5 条，每条一行、可验证。
5. `## Output`：`**交付：**` 一句 + `### Template` 一份模板；不要「字段表 + 模板」两份。
6. 所有 heading 英文；H3 只出现在 `## Workflow` 和 sub-key（`Is/Is not`、`Must/Must not`、`Template` 等）。
7. 一条规则只写一次；删 `What / Workflow / Constraints / Output` 之间的重复。
8. 产出后跑 `skx check`；用 `skx graph` 看 pipeline 依赖/环。

## Output

### Template

````markdown
---
role: atom
desc: <触发句>
---

## What

### Is
<一句话定义>

### Is not
<边界>

## Workflow

### 1. <动作>
1. ...

## Constraints

### Must
1. ...

### Must not
1. ...

## Output

**交付：** <一句话>

### Template

<在这里放输出模板>
````
