# zzz — personal prompt router

`/zzz <name>` 路由到 `references/**/<name>.md` 并执行。composite 按 frontmatter
`pipeline` 串行起 sub-agent，父 agent 合并 artifact 并输出 ledger。

## 使用

```sh
skx route --dir <skill_dir>/references <name>
skx list --dir <skill_dir>/references          # catalog
skx check --dir <skill_dir>/references
skx graph --dir <skill_dir>/references
skx stats
```

## 新增 / 修改 prompt

1. 读 `SKILL.md` 的 `## contract`（唯一结构契约）。
2. 按 `write-prpt.md` 的 authoring 流程写。
3. 跑 `skx check`；error 不算完成。

## 文件约定

- `references/**/<name>.md`：routable prompt；name = 文件名 stem。
- dot 文件 + `internal: true`：只能被 cross-ref，不参与路由；两者必须同时出现。
- `references/write-prpt.md`：authoring meta prompt。
- `.mapping.md` / `.TableCate.md`：internal cross-ref，不直接路由。

## 统计

`skx route` 写 `~/.claude/zzz-stats.json`；`skx stats` 读取。
