---
role: atom
desc: 主题知识参考包 —— 给定 topic，从 data / wiki / blog 三源汇集为「参考包」注入上下文。
---

## What

### Is

针对一个或多个（逗号分隔）topic，从三个数据源汇集知识参考：

- data: `data-cli dump gh` → topic 记录（htu/hti/hto/des/record）
- wiki: `docs/wiki/<tag>/<type>/<topic>/` 的 `summary.md` + `<topic>.md`
- blog: record 中带 url 的条目 → 本地 `docs/blog/` 文章

输出固定结构的「参考包」，每条引用带来源路径/日期。产物只进对话上下文，不写盘。

### Is not

不是结论/答案生成器；输出是参考资料，事实需另行验证。
不是 blog 全文检索：blog 收录权完全归 data YAML 的 record url 字段，不做 grep。
不抓取外部 URL（v1 只处理本地可解析的 blog）。
不做别名/同义词；多 topic 用逗号显式给。

## Input

### Params

- topic: 必填。topic 名直接给；若是完整问题 → 在输出末尾附「建议的 topic 候选」清单，不自行猜 topic 执行。未知 topic 时输出可用 topic 前缀清单（前 20），不猜不改名。
- 支持逗号分隔多 topic（如 `agent-fwk,agent-memory`）。

## Constraints

### Must

1. 输出必须包含模板全部段落：标题、data、wiki、blog、coverage manifest；缺一段即失败。
2. 不是 source of truth：输出带「非结论来源」声明；每条引用带来源路径 + 日期。
3. 禁止藏着缺失：任一步失败/缺文件都要如实列进 manifest。
4. 禁止把并集当证据：只读当前 topic 的 `summary.md` + `<topic>.md`。

## Workflow

### Index Lookup

1. 数据根目录 = `/Users/luck/Desktop/docs`（data-cli 用相对路径 `data/`，必须在 docs 根执行）。工作目录不在 docs 时，先 cd 过去或 `--path` 指向它。
2. 执行 `data-cli dump`（无参）→ 全量索引（tag → types → topics）；对每个 topic 定位其 tag/type（多个命中取第一，标歧义）。
3. 工具不可用/数据路径不符 → fallback：直接读 `docs/data/gh/<tag>/*.yml` 定位 topic。

### Fetch Three Sources

1. data：`data-cli dump gh --tag <tag> --type <type> --topic <topic>`（或 fallback 从 yml 提取）→ 按 kind 取字段：type → htu/hti/hto；repo → repo 数组；两类都有 record 数组（取带 url 的条目入 blog 步）。
2. wiki：读 `docs/wiki/<tag>/<type>/<topic>/{summary.md,<topic>.md}`；文件不存在标 absent，不中断；至少缺 `<topic>.md` 时只读 summary.md。
3. blog：对 record 中每个 url 条目：blog 域 → frontmatter slug 精确匹配 → 文件名包含尾段 → `docs/blog/` 全库匹配并读取；非本地域 → 保留 URL 不抓取，manifest 标 remote。
4. 防漏层：`ls docs/blog/<tag>/<type>/`（存在时）→ 列表与 record 收录集合比对；不在 record 中的文件列入 manifest 未收录 candidates。
5. 跳过含 `# [Archive` 的注释段；record 数组中仅带 url 的条目进入 blog 引用，纯 des 条目（移除/变更历史）跳过并在 manifest 计数。

### Assemble

1. 按 Output 模板输出；topic 无任何数据，或 blog 全是 remote → manifest 中显式提示。

## Output

**交付：** 一个「参考包」，含固定段落 + coverage manifest。

### Template

```markdown
## 参考包: <topic>

**非结论来源：** 以下为参考资料，事实需另行验证。

### data
- <htu/hti/hto/des/record 摘录> — source: <path> (date)

### wiki
- <summary/topic 摘录> — source: <path> (date)
（absent 时标「absent」）

### blog
- <标题 / 摘要> — source: <path> (date)
（remote 时保留 URL，标 remote）

### coverage manifest
- data: <命中/缺失>
- wiki: <命中/缺失/absent>
- blog: <命中/remote/未收录 candidates>
```

## Self-check

- [ ] 输出含全部分段：data / wiki / blog / coverage manifest
- [ ] manifest 与实际执行的命令一致（含 fallback / remote 标记）
- [ ] archive、移除/变更（无 url）条目未进入上下文
- [ ] 未读 log.md、未做关键词抓取、未抓取外部 URL 内容
