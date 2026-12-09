---
role: composite
desc: 同类竞品逐项 ✅❌ 对比；输出阶段串行调度 table2yml
pipeline:
  - table2yml
---

## task

### is

对同类竞品逐项 ✅/❌ 对比，并说明每个判断的依据。

### is not

不是单个 repo 深入分析（repo）；不是工具形态裁决（tools-eval）。

### input

- 一组同类竞品/方案。

## rules

### must

1. 维度数量 4–8 个，每个维度说明「为何选这个维」。
2. 单元格必须是 ✅ 或 ❌ + 半句事实依据。
3. 结论 ≤3 条；若目标是 X 倾向 Y 要给出理由。

### must not

1. 禁止无依据的主观形容词堆砌。

## workflow

### choose dimensions

1. 列出维度表：维度 / 为何选这个维 / 不选哪些常见维（可选）。

### comparison table

1. 行 = 方案，列 = 对比维度。

### output yaml

1. 对比表产出后，串行起 table2yml sub-agent 把表转成 YAML codeblock。

## output

**交付：** 对比表 + 结论 + table2yml 的 YAML。

### template

```markdown
| 维度 | 为何选这个维 | 不选哪些常见维（可选） |
|------|--------------|------------------------|
| ... | ... | ... |

| 方案 | 维度1 | 维度2 | ... |
|------|-------|-------|-----|
| 方案A | ✅/❌ + 依据 | ... | ... |

## conclusion
- 若目标是 X，倾向 Y，因为 …
```

```yaml
- name: <方案A>
  <维度1>: <值>
  <维度2>: <值>
```
