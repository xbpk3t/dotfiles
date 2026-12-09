---
role: atom
desc: Nushell 脚本的写法与审查；机械规则以 nu-lint 为准，这里只留设计、安全与语义判断
---

## What

### Is

写或审查 Nushell（`.nu`）脚本的执行契约。格式、命名、类型、常见命令替换等机械规则以 nu-lint 为唯一事实源；本 prompt 只补 linter 管不到的设计、安全与语义判断。

### Is not

不是 Nu 语法教程；命令签名用 `nu -c 'help <cmd>'` 或官方 book 查。
不是 linter 的替代；交付前必须过 nu-lint。

## Gates

**Q:** 本次改动涉及 `.nu` 文件吗？

## Constraints

### Must

1. 交付前跑 `task -g pc:hook -- nu-lint`（仓库根）或 `nu-lint check -c .github/linters/nu-lint.toml`；有 violation 先修。预览自动修复用 `nu-lint fix --dry-run`。
2. 有副作用的脚本必须支持 `--dry-run`，并打印即将执行的全部外部命令（含 cleanup/delete）。
3. 用户输入参与路径时做 traversal 校验；外部命令参数分离，不拼 shell 字符串。
4. 凭证用 `with-env` 限定作用域，不写进全局 `$env`。
5. 临时文件用 `mktemp`；删除前校验路径类型与范围。
6. 同一初始化逻辑重复 2–3 次即提取为 `get-xxx-config`，返回 record。
7. 需要 caller 侧环境改动用 `def --env`；`source` / `use` 的路径必须是 `const`。
8. 复杂脚本按 Helpers → Core Logic → CLI Entry 分段；入口用 `main` / `main <sub>`。

### Must not

1. 禁止把不可信输入交给 `nu -c`、`source`、`^sh -c` 或任何解释执行路径。
2. 禁止可预测的 `/tmp` 文件名。
3. 禁止在 `main` 以外的函数里 `exit`。
4. 禁止重复 linter 已覆盖的格式、命名、类型规则——以 nu-lint 输出为准。

## Security

### Input

```nu
# ❌ 不可信输入进入执行路径
^nu -c $user_input
^sh -c $'echo ($user_input)'
^nu $user_script

# ✅ 参数分离
^ls $user_path
run-external 'ls' $user_path
```

### Path

```nu
# ✅ traversal 校验（尾部分隔符防 sibling 前缀绕过）
let base = ($base_dir | path expand)
let full = ($base | path join $name | path expand)
if not ($full == $base or ($full | str starts-with $"($base)/")) {
    error make {
        msg: $'Path traversal: ($name)'
        label: {
            text: $'($name) escapes ($base)'
            span: (metadata $name).span
        }
    }
}
```

### Credentials

```nu
# ✅ 最小作用域 + header 走 stdin，避免 token 进 argv
with-env {API_KEY: (open ~/.secrets/api_key | str trim)} {
    $'header = "Authorization: Bearer ($env.API_KEY)"' | ^curl --config - $url
}
```

### Temp

```nu
# ✅ 唯一临时文件
let tmp = (^mktemp | str trim)
'data' | save --force $tmp
rm $tmp
```

## Semantics

### Pipeline

- `$in` 与参数不可互换；消费 pipeline 输入时声明 I/O：`def f []: list -> list { $in | ... }`。
- `$in` 可在 block 内多次引用；需要跨步骤复用或避免重复求值时先 `let input = $in`。

### Mutability

- 默认 `let`；`mut` 只在没有函数式替代时使用。
- 闭包不能捕获 `mut`；用 `reduce` / 内建命令，必要时改 `for`。
- `source` / `use` 需要 parse-time 常量：用 `const`，不是 `let`。

## Design

### Config record

需要多处重复的初始化（路径、容器名、凭证、默认值）提取成 `get-xxx-config`，返回 record；主函数先取 config，再分 `dry-run` / 真实执行。

### Dry-run

输出必须完整一致：打印即将执行的所有外部命令与关键参数，不只是「would do something」。

### Layout

纯工具函数（`find-xxx` / `read-xxx` / `get-xxx` / `build-xxx`）放文件顶部或独立 `lib/` 模块；核心逻辑与 CLI 入口分开。

## Workflow

### Read

1. 先读同目录与相邻 `.nu` 的约定（命名、helpers、错误风格）。
2. 外部命令先用 `--help` 确认参数，不凭记忆。

### Write

1. 先定结构（helpers → config → core → main），再写实现。
2. 有副作用就先写 `--dry-run` 分支。

### Verify

1. 跑 nu-lint，修完再交付。
2. 跑一次 `--dry-run`，核对打印的命令与参数。
3. 汇报：改动文件、入口命令、dry-run 输出、风险与回滚。

## Self-check

- [ ] nu-lint 通过
- [ ] 不可信输入没有进入解释执行路径
- [ ] 凭证作用域最小
- [ ] 有副作用则有完整 dry-run
- [ ] 重复初始化已提取
