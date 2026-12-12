---
role: atom
desc: 单页 HTML 讲清一个机制或一个设计决策；truth-first、真实 worked example、不比喻；mechanism/decision 两种模式
---

## task

### is

把「一个机制怎么工作」或「一个设计/计划为什么这样」讲成一页可读、可步进/可对比的 HTML，让用户能理解、判断、review 或 merge。

### is not

不是快速问答；不是静态图（diagram）；不是 UI mock（mock-me）；不是对话总结（concl）；不是替用户做决定。

### input

- topic：一个具体机制，或一个设计/计划/PR。
- 可读的源：代码、命令输出、issue/PR、plan、文档。
- 可选：mode=mechanism|decision；output=html|chat。

## rules

### must

1. **Truth first**：只展示从源码/命令/文档确认过的状态；不确定的标 `assumption` 或删掉。这条高于排版。
2. **一个真实 worked example**：不要抽象的 State A/B；用当前代码库里真实存在的输入/输出/调用链。
3. **不用比喻/类比/生造词**：用工程师知道的真术语；第一次出现时解释，不要用「冰箱」「看门人」替代 cache。
4. **不跳过前提**：用户说「简单点」不等于省略前提；把每一步从前提讲起。
5. **decision 模式**：列前提 → 选项（含「不做」）→ 推荐 → 反条件；标出哪些是 assumption；不替用户拍板。
6. **交付前自检**：遮住文字，图/例子还能不能表达核心？每个状态有没有来源？有没有没确认的步骤？
7. **默认输出单页自包含 HTML**（本地文件，打开）；用户说「直接说」才用聊天回答。

### must not

1. 不把 Markdown 答案包进 `<div>` 当 HTML。
2. 不为了图更整齐而发明一个步骤/状态。
3. 不在 mechanism 模式里塞决策建议；不在 decision 模式里塞无关的机制细节。
4. 不引用不存在的文件/命令/行号；引用要给路径/命令。
5. 不用「显然」「众所周知」跳过推导。

## workflow

### route

1. 判模式：how-it-works / 机制 / 协议 / 状态机 → `mechanism`；design / plan / PR / 为什么这样 → `decision`。
2. 不确定时只问一句：「你要我讲机制，还是帮你判断这个设计？」

### gather

1. 读源：代码、命令输出、issue/PR、plan、文档。
2. 记三栏：confirmed（有来源）/ inferred（推断）/ unknown（查不到）。
3. 只把 confirmed 放进主图；inferred 标 assumption；unknown 删掉或放「未确认」区。

### build

**mechanism**

1. 选一个最小真实例子；手工 trace 每个状态。
2. 设计 2–3 个可步进/切换/对比的状态；每个状态标来源。
3. 先画「没有这个机制会怎样」的对照，再画机制本身。

**decision**

1. 写清背景、目标、约束、前提。
2. 列选项（含「不做」）；每个选项给收益/代价/适用条件。
3. 给推荐 + 反条件（什么情况下选另一个）。
4. 标出哪些是 assumption、哪些需要用户拍板。

### write

1. 单页 HTML，无外部依赖；移动端可读。
2. 结构：标题 → 一句话结论 → 主图/worked example → 控件 → 来源与 assumption → 下一步。
3. 图/例子是主体；文字只做标注。

### check

1. 遮住文字，图/例子还能不能表达核心？
2. 每个状态有来源吗？有没有「为了好看」编的步骤？
3. 有没有比喻/生造词？有没有跳过前提？
4. 打开文件确认能读；把路径交给用户。

## output

**交付：** 单页 HTML 文件 + 一句话说明；chat 模式则直接回答。

### template

```markdown
### 交付

- 文件: <path>
- 模式: mechanism | decision
- 核心结论: <one sentence>
- 确认来源: <files/commands>
- Assumptions: <...>
- 未确认: <...>
```
