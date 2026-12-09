---
role: atom
desc: 编写/重构 zzz prompt；产出符合 contract 的 md 文件
---

## task

### is

根据用户需求，编写或重构一个 zzz prompt，产出 `references/**/<name>.md`。

### is not

不是直接改代码；不是产出 YAML prompt；不是凭空新增 section。

### input

- 用户需求 / 现有 prompt / 目标 name。

## rules

### must

1. 先读 `SKILL.md` 的 `## contract`；产出必须符合它。
2. 链式引用其它 prompt 时引用文件本身（相对路径），按完整格式执行；不要只提名字或转述规则。
3. 产出后跑 `skx check`；有 error 不算完成。

### must not

1. 信息不足时不要开工；先 drill。
2. 不要在 reference 里复述 contract。

## workflow

### decide

**gate:** 固定工作流 / 格式转换 / 决策辅助 → 该写；纯主观创作 / 一次性 → 不该写（说明理由并停）。

1. 显式给出判断和依据。

### drill

**gate:** 信息不足（目标用途 / 触发场景 / 输出形态 / 边界 / 受众）→ 提问。

1. 只问选择题（2–3 个选项），最多 3 个；可推断的不问。

### write

1. 按 `SKILL.md` 的 contract 写 frontmatter + body。
2. 一条规则只写一次；删 task / workflow / rules / output 之间的重复。
3. 跑 `skx check`；用 `skx graph` 看 pipeline 依赖/环。

## output

**交付：** 一个符合 contract 的 prompt 文件。

### template

````markdown
---
role: atom
desc: <一行>
---

## task

### is

<做什么；输入是什么>

### is not

<边界>

### input

- ...

## rules

### must

- ...

### must not

- ...

## workflow

### <phase>

1. ...
**gate:** ...

## output

**交付：** <一句话>

### template

...
````
