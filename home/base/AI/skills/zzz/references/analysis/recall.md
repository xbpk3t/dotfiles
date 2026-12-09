---
role: composite
desc: 闭卷召回：出题→作答→批改→gap 收敛；类比仅用户确认后 sub-agent。Teach=3w3h / Test=mdscc（双切，不并）。
pipeline:
  - analogy
---

## task

### is

闭卷召回：出题 → 停等作答 → 批改(0/1/2 + gap) → [gap 未闭合] 最多 1–2 轮追问 → 询问类比/展开 → 用户确认后起 sub-agent 合并 → next hint。
坐标：3w3h=Teach；mdscc=Test（主 role = meta|derive|sol|cost|case|l3）；kind=topic 策略；qs=题面细节。

### is not

不是先讲、先搜标准答案全文、先贴 mdscc 答案。
不是 roadmap/profile 落盘、HTML、跨 session resume、完整 diagnose 问卷。
不是用 /sigma 替代本 skill（sigma 不认 kind/mdscc/maps）。

### input

- topic / 题源（data/gh 的 qs / ww / 3w3h 条目或用户指定范围）。

## rules

### must

1. l3 = 跨挂/maps 向；题面是 ops/CLI/监控时批改禁止建议改 mdscc.meta。
2. meta 必须是一句第一性原理式问题；禁止 FAQ / 步骤 / 监控清单。
3. gap = 0/1 分点对应的可修正缺口（role/上挂/关键词/绝对化/假 maps），不是「整章不会」。
4. mdscc 与 3w3h 是提炼关系（meta←why，case←ww），不是字段别名；禁止并进。

## workflow

### coordinate system

1. topic 级 meta 全 topic 共用一条；qs 没有自己的 mdscc.meta。
2. 若 data/gh 无 mdscc：可从 why/ww/qs 推断临时 spine，标明 spine: inferred；主 role 词表仍用 mdscc，不要改考 3w3h 六字段当主 role。

### quiz

1. 每轮优先 1 题；用户明确要求多题再多抛（批改仍逐题）。
2. 题源：当前 topic、data/gh 的 qs / ww / 3w3h 条目、或用户指定范围。
3. 有上下文时标明来源（如「来自 ww」「来自 qs」）；声明建议的主 role（只给 role 词，不泄露答案要点）。
4. 发出题面后附答题格式，然后停止等待。
5. 答题格式：role（meta|derive|sol|cost|case|l3）/ 上挂: <topic>（<kind>）/ 闭卷-meta（该 topic 元问题，一句）/ 闭卷-本题（直接回答题面）/ 可选-maps（一句异层同构；不会就写「无」或「想知道」）。

### grade

**gate:** 用户已交卷；出题后未交卷则停止等待。

1. 可轻量核对硬事实；网络不可用则标 offline，不挡批改。
2. 分数与 gap：0=方向错/当 FAQ/零关键词/空白 → 必有 gap；1=方向有但错位/绝对化/漏关键词 → 列 gap；2=主 role 合理 + 贴 meta + 本题在点上 → gap 可空。
3. 必查：上挂仪式；role（mdscc 主 role，3w3h 仅副）；case 绝对化（用需求语言）；关键词答全；过满表述（半对也降分并点破）；骨架建议最多一句。
4. 批改输出：逐题 role、meta/上挂、本题贴题与否、maps 质量、分 0/1/2、gap 列表（可空）；多题：总分表 + 本轮习惯结论。
5. 用户写 maps「不知道/想知道」时：批改里可先给一句合格 maps 供对照；要展开多条同构或类比表，必须走询问 + pipeline。

### converge

1. 取：1–2 问/轮、针对 gap 追问、mastery 后再下一题。
2. 若本题 gap 非空且用户未声明跳过：最多 1–2 轮定向追问（只问不灌答案），再根据新答更新分与 gap。
3. Mastery 门槛：本题达 2 分，或用户明确「跳过/下一题」→ 才出下一题。
4. 追问轮次用尽仍 <2：在批改结论中标 mastery: open，进入询问（类比/展开）帮助补 gap，不要假装已掌握。

### ask

1. 默认都不做；可多选：是否需要【类比】（→ pipeline analogy）？是否需要就 gap 做简短【展开】（父 agent 短讲，不走 pipeline）？
2. 未明确同意前，禁止输出类比列表正文或长讲解。

### pipeline analogy

**gate:** 用户明确确认 analogy；未确认 → ledger 记 skipped: analogy — 用户未确认。

1. 按 SKILL.md 的 composite 规则起一个 analogy sub-agent，只执行 analogy 的 body。
2. 父 agent 合并 artifact；不得与 artifact 矛盾。
3. 展开仅针对 gap 短讲，不整章重讲、不输出未确认的类比长文。

### wrap up

1. 点头项（pipeline / 展开）输出完即收束。
2. 同对话续练：可针对 gap 再出 1 题（仍闭卷）。无跨 session 自动 resume。
3. 输出 `## next`：下一题方向 / mdscc 键 / write: 不写 data/gh / skip。

### verify

- [ ] 首轮结束时声明了 pipeline 未启用（skipped）？
- [ ] 未在用户确认前输出类比长文？
- [ ] 批改给了分 0/1/2 + gap 列表？
- [ ] Mastery 门槛严格（2 分或明确跳过才下一题）？

## output

**交付：** 批改输出 + next。

### struct

| key | val |
|-----|-----|
| 批改输出 | 逐题 role、meta/上挂、贴题与否、maps 质量、分 0/1/2、gap 列表 |
| next | 下一题方向 + mdscc 键 + write/skip |
