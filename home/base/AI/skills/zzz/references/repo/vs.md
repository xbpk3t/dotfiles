---
role: composite
desc: 同类竞品逐项 ✅❌ 对比；输出阶段串行调度 table2yml
pipeline:
  - table2yml
---

## What

### Is

给我画个 table 进行对比。慎重选择对比项，并告诉我为什么你做出这个判断。

直接用 ✅、❌ 逐项对比并标记优劣。

## Constraints

### Must

1. 维度数量 4–8 个，每个维度说明「为何选这个维」
2. 单元格必须是 ✅ 或 ❌ + 半句事实依据
3. 结论 ≤3 条，若目标是 X 倾向 Y 要给出理由

### Must not

1. 禁止无依据的主观形容词堆砌。

## Workflow

### Choose Dimensions

1. 列出维度表：维度 / 为何选这个维 / 不选哪些常见维（可选）。

### Comparison Table

1. 行 = 方案，列 = 对比维度。

### Output YAML

1. 对比表产出后，串行起 table2yml sub-agent 把表转成 YAML codeblock；并入位置见 Output。

## Output

### Template

```markdown
| 维度 | 为何选这个维 | 不选哪些常见维（可选） |
|------|--------------|------------------------|
| ... | ... | ... |

| 方案 | 维度1 | 维度2 | ... |
|------|-------|-------|-----|
| 方案A | ✅/❌ + 依据 | ... | ... |

## Conclusion
- 若目标是 X，倾向 Y，因为 …
```
