# zzz — personal prompt router

## 动机

这些 prompts 的 source，都是我日常经常输入的内容，以及之前存在
alfred snippets 里的。为了在 export 的 markdown 里不出现大段重复，
把它们做到 skills 里，通过 slash 直接调用。

## 命名与 frontmatter

- `name` = **filename stem**（路由名 = 文件名），不在 frontmatter 声明。
- `role`: `atom` | `composite`。
- `desc`: 短说明。
- composite 用 frontmatter `pipeline` 声明依赖；body 写适用性/并入规则。

```md
---
role: atom
desc: …
---

## What
### Is
…
```

```md
---
role: composite
desc: …
pipeline:
  - brk
  - vs
---
```

改完 prompt 后无需额外命令：`skx route` / `skx check` / `skx graph` 直接读 `references/**/*.md`。

## 结构约定

- **无 H1**；结构 heading（H2/H3）英文，正文中文。
- H2 固定顺序：`What → Input → Gates → Constraints → Workflow → Output → Self-check → Hint`（缺省可跳过）。
- sub-key 用 H3：`### Is` / `### Is not`、`### Must` / `### Must not`、`### Params` / `### Source`、`### Gate 1`、`### Format` / `### Struct` / `### Template`。
- `## Workflow` 的 phase 用 H3 动作名（如 `### Explore`、`### Grade`）；不编号（recall 除外已去编号）。
- `## Output` 统一用 `### Template`；不再有 `### Few-shot`；以字段表为契约的 prompt 可保留 `### Struct`。
- 一条规则只写一次；删 `What / Workflow / Constraints / Output` 之间的重复。
- 总字数 >3000 只 warning，不阻断；不拆文件。

## dot file 约定

`skx route` 跳过 hidden（dot-prefixed）的 `.md`，如 `.TableCate.md`。
hidden 仅作为 cross-reference 目标，不直接可路由；`pipeline` 指向 hidden 会报 error。
`.mapping.md` 目前 hidden；recall 暂时只保留 `analogy` pipeline，mapping 恢复后再加回。

## cross-reference / dispatch

- composite 的依赖声明在 frontmatter `pipeline`；适用性规则在 body，产物并入位置在 Output。
- **凡 `pipeline` 非空：默认每个启用步单独 sub-agent（串行），父 agent 只编排与汇总**（见 `SKILL.md`）。
- soft 后续只写在 body（如 repo 文末可参考 vs），不写进 `pipeline`，不自动 fan-out。
- 嵌套 composite：子步仍走 sub-agent；纯格式变换（如 vs→table2yml）可在同一 vs-agent 内串跑以免丢表。
- 避免 loop hell；`skx graph` 做环检测。

## 坐标系（Teach / Test）

- **3w3h** = Teach / 说明切（讲清楚）；YAML 项强制 `【kw】问题？ # 答案`，文末给 `## next`。
- **mdscc** = Test / 闭卷骨架（meta/derive/sol/cost/case）；**不并进** 3w3h。
- **recall** = composite：出题批改 + gap 收敛；`pipeline: [analogy]`（mapping 暂 hidden），仅用户确认后 sub-agent。

## 统计

- 路由命中由 `skx route` 自动写入 `~/.claude/zzz-stats.json`（array：`name` / `count` / `last_ts` / `target`）。
- 旧 `zzz-stats.jsonl`（及旧 KV 结构）**忽略**（不读不迁）；需要时手动删除。
- 看频次/降级建议：`skx stats`。

## 维护

- 定期跑 `skx stats` 看频次，低频可 hidden 或删。
- 保证 prompts 质量与使用频率。
- 改完 prompt 后：`skx check`（默认校验部署后的 `~/.claude/skills/zzz/references`；warnings 不阻断）。
  改源码未 rebuild 前用 `skx check <repo>/home/base/AI/skills/zzz/references`，或设 `export SKX_DIR=<repo>/home/base/AI/skills/zzz/references` 免敲。
- 建议配合 `skx graph` 看 pipeline 依赖与环。
