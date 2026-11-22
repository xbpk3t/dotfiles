---
role: atom
desc: 替代方案探索；seed-aware；类别路由 + 四通道并搜；peer/covers 标签 + 质量底线；batch 模式并行
---

## What

### Is
替代/备选/同类型的探索：以具体工具/框架/方案为 seed，做两波 fan-out 搜索（先发散找候选，再用 IKEA/FH 定位）。第一波四通道并搜，候选必须带同类证据 + 来源 URL。

### Is not
不是按目录惯性只搜 GitHub tag / awesome-list；不是 seed 套 seed（仅带一次 name）；不是主动展开单个候选的深度分析（那是 repo / vs 的事）；不是全量 slop 打分（只做轻量质量底线）。

## Input

### Params

- mode: single | batch

## Constraints

### Must

1. seed 必给：用户输入的具体工具/框架/方案。

## Workflow

### Mode Decision

1. mode == batch → 每个 seed 起一个独立 sub-agent 并行执行本 prompt（phase 1~4），全部收齐后合并去重汇总；mode == single → 以下 phase 1~4 单线程完整跑

### Category Routing (state strategy first)

1. 判断 seed 属于哪类，选查询策略：能力类（找能做的事）→ gh search code "<kw>" --filename SKILL.md 或 plugin.json；库/框架类（通用）→ GitHub Search 多 topic 交集；生僻/名字花哨 → code search 兜底；结果 >1000 → stars: 区间二分切分
2. 若是库/框架类：记下 seed 的 topics + primary_language，供后续通道复用

### Wave 1: Four Channels (candidate mining)

1. C1 ossinsight：get-repo-collections?repoId=<seed id> 拿 collectionId → collection-*-history-rank 拿同 collection 列表；无映射标 N/A，降级 trending-repos?period=past_week&language=<seed语言>。
2. C2 GitHub API：从 description/topics/README 生成 6 类查询（描述短语 / topic 交集 / 同义 / 领域+语言 / 功能改写 / category 上溯），每类 1 条 + stars:>500。
3. C3 GitHub API：同一意图 4-5 个关键词变体（含同义），从长到短级联，最短核心名词兜底；无 stars 过滤档只取前 3 并过质量底线。
4. C4 Sourcegraph：repo:has.topic(<seed topic>) type:repo fork:no display=3，按 stars 过滤；SSE 空/超时 → GitHub topic search（topic:<seed topic>+stars:>500）。
5. 四通道并发请求（C1/C2/C3/C4 同时发，收齐后合并），每通道输出 2～5 个候选，全部带来源 URL

### Wave 1 Merge: Dedup + Tags + Quality Floor

**Gate:** 四通道候选已产出

1. 去重：按 repo 名合并四通道结果，标注来源通道
2. 只保留命中 ≥2 视角的候选；禁止同视角内保留定位近似的
3. 关系标签：peer = 同层可替换（问题域、职责定位、输入输出相当）；covers = 比 seed 更全面（范围包含 seed 且不止）
4. 质量底线过滤：fork/star 比 <5% 标记假 star 嫌疑；2 年未更新标注 inactive；零 tool-call 候选打回（防训练数据幻觉，无 URL 验证即打回）
5. 输出 ## Wave 1 — 候选 表格：候选 / 视角 / 关系 / 证据 / 来源URL（repo 本身）。

### Wave 2: IKEA / FH Positioning

**Gate:** 第一波候选已产出

1. FH 视角反问：一句反问「你其实不是想要 A，而是想要 …？」；若无明显线索写「定位待补」
2. 宜家效应检查：为什么目前是此 seed（顺手/生态锁定/历史决定）；seed 的隐形成本（维护/集成/认知/迁移）；真需要替换吗（替换成本 > 实际差距时建议留守）
3. 输出 ## Wave 2 — 定位：seed 定位（反问/隐形成本/是否推荐换）+ 候选快筛表（推荐场景/不建议场景/迁移成本/备注）+ 最终建议（一句）。无强替代时给留守卡片：留守理由 + 何时才值得再看替代

### Search Log

**Gate:** 全部候选已产出

1. 输出 ## Search Log：查询策略数 / 候选数 / 过滤数 / URL 验证数，供用户重跑或调阈值；通道级失败（C1 N/A / C4 fallback）在此显式记录

## Output

**交付：** seed 定位（反问 + 隐形成本 + 是否推荐换）+ 候选快筛表；随后输出 Wave 1 / Wave 2 / Search Log。

### Template

```markdown
## Wave 1 — 候选

| 候选 | 视角 | 关系 | 证据(为什么同类) | 来源URL |
|------|------|------|-----------------|---------|
| <name> | <编号> | <peer/covers> | <共享topic/同collection/生态同源> | <github.com/owner/repo> |

## Wave 2 — 定位

seed 定位：
  反问：…
  隐形成本：…
  是否推荐换：<推荐留守 | 推荐探索 | 不好说>

候选快筛：
| 候选 | 推荐场景 | 不建议场景 | 迁移成本 | 备注 |
|------|---------|-----------|---------|------|

最终建议：<一句结论>

（无强替代时：留守卡片 + 何时值得再看替代）

## Search Log

- 查询策略数：<N>（类型路由 + C1~C4 各通道查询数）
- 候选数：<N> / 过滤后：<N>
- URL 验证数：<N>/<N>
- 通道失败记录：C1 N/A / C4 fallback …
```

## Hint

- **If:** 输出了 peer 候选 → **Then:** 提示 /zzz vs 做对比分析
- **If:** 用户选定方向后需深入 → **Then:** 提示 /zzz repo 做仓库分析
- **If:** 假 star 嫌疑候选 → **Then:** 人工复核或替换
