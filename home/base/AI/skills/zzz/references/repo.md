---
role: atom
desc: 按需介绍/评估 repo；dive（N=1）与 explore（N=k）共用身份、fit、证据与判断；默认 dive
---

## What

### Is

以 repo 为锚点，先取「我的需求」，再产出按需的 repo brief：是什么、是否适合我、关键机制、同类、风险、判断。

- dive：深看一个 repo（N=1）。
- explore：横向找同类并浅评（N=k），需要时对 top 1–2 做 dive。

### Is not

不是 README 翻译或通用介绍；不是 code audit / tutorial；不是全量对比（交给 vs）；不是最终决策对齐（交给 choose）；不是工具形态裁决（交给 tools-eval）。

## Input

### Params

- repo：URL / owner/name / 本地路径（必填）
- need：replace（评估锚点能否换掉当前方案）/ adopt（采用锚点）/ learn（搞懂锚点）/ scan（扫一眼锚点）；可自动推断，推断不出先问一个选择题
- mode：auto | dive | explore（默认 auto；问「替代/还有别的/同类」→ explore；介绍/评估/该不该换 → dive）
- depth：l1 | l2 | l3（默认 l2；l1 只给身份，l2 加机制，l3 加代码级，仅点名）

## Gates

### Gate 1

**Q:** repo 能唯一解析吗（canonical URL / 默认分支 / 最新 release 或 commit 日期）？
**Fail:** 先要求用户给准确 repo，不猜。

### Gate 2

**Q:** need 明确吗？
**Fail:** 只问一个选择题（replace / adopt / learn / scan），不写通用介绍。

## Constraints

### Must

1. 每个候选与关键断言必须有来源 URL；无 URL 或零 tool-call 即打回；deepwiki / zread 只作地图，关键断言回源码或官方文档验证。
2. 证据层级：源码 > 官方文档 / README / release > 第三方 > AI wiki；标 verified / claimed；钉日期与版本。
3. 身份必须写：是什么、不是什么、类别、成熟度、license、活跃度、当前版本。
4. 需求→能力 fit 是主表：需求 / 它怎么满足 / 证据 / 判断；有 dealbreaker 必须显式说。
5. 判断用固定词：adopt | keep | replace | watch | avoid；给反条件（什么情况结论翻转）和留守卡片（建议留守时）。
6. 输出候选 ≤5；所有候选只到 l1；锚点 repo 与 top 1–2 到 l2；l3 仅点名。
7. explore 覆盖 5 视角：同问题域 / 直接竞品 / 同抽象层 / 升级降级 / 相邻生态；标 peer（同层可替换）或 covers（范围包含锚点）。
8. 质量底线：2 年未更新标 inactive；fork/star <5% 标假 star 嫌疑。

### Must not

1. 不写通用 README 摘要；不把 feature list 当 fit。
2. 不做全量对比、决策对齐、代码审计、工具形态裁决。
3. 禁止凭记忆给 repo 或断言；无 URL 即打回。
4. explore 不 dive 所有候选。

## Workflow

### Intake

1. 解析 repo、need、mode、depth；取 canonical URL、默认分支、最新 release/commit 日期。
2. auto 判 mode（规则见 Params）；仍不清楚先 dive 锚点 repo。

### Identity

1. 一句话定位 + 是什么/不是什么 + 类别（上位/下位/相邻）+ 成熟度、license、活跃度、版本。
2. 只写与 need 相关的身份事实；其余进证据表。

### Fit

1. 把 need 拆成 2–5 条可检验需求。
2. 每条给：它靠什么机制满足 / 证据 URL / 判断（满足/部分/不满足）；列 dealbreaker。

### Dive

1. 按 need 选讲：核心抽象、数据/控制流、扩展点、部署形态、失败模式。
2. 意图补丁：learn → 阅读路径（入口文件/核心模块/示例，放下一步）；adopt → 运维/升级/集成；replace → 差距/迁移成本；scan → 信号与时机。

### Explore

**Gate:** mode == explore，或用户要求定位同类。

1. 按 5 视角各拉 2–5 个候选（工具不限：GitHub search / web / deepwiki 等），全部带 URL；合并后输出 ≤5。
2. 去重合并：保留命中 ≥2 视角的；同视角内定位近似的只留一个；标 peer/covers；过质量底线。
3. 输出候选表（l1）；只对 top 1–2 做 l2 快评，不 dive 全部。

### Verdict

1. 风险与隐形成本：维护 / 集成 / 迁移 / 认知 / lock-in。
2. 给判断 + 反条件 + 留守卡片 + 下一步（读/跑/试）。

## Output

### Template

```markdown
## TL;DR
- 是什么：…
- 适不适合我：…
- 建议：<adopt|keep|replace|watch|avoid>

## 身份
| 项 | 值 | 证据 |
|-----|-----|------|
| 类别/定位 | … | … |
| 不是什么 | … | … |
| 成熟度 | … | … |
| license / 版本 / 最近更新 | … | … |

## Fit
| 我的需求 | 它怎么满足 | 证据 | 判断 |
|----------|------------|------|------|

## 机制（按需，dive）
…

## 同类/替代（按需，explore）
| 候选 | 视角 | 关系 | 证据 | URL |
|------|------|------|------|-----|

## 风险与隐形成本
…

## 判断
- 结论：…
- 反条件：…
- 留守卡片（若适用）：…
- 下一步：…

> 证据：<N> 个来源，最新 <date>
```

## Hint

- **If:** 有强 peer 候选 → **Then:** 提示 /zzz vs 做逐项对比
- **If:** 需要最终决策/对齐 → **Then:** 提示 /zzz choose
- **If:** 需要判断工具形态（keep/drop/replace、CLI/网页） → **Then:** 提示 /zzz tools-eval
- **If:** 需要逐模块拆解机制 → **Then:** 提示 /zzz brk
