---
role: atom
desc: 供应链加固审计；范围取 depsguard 支持面 ∩ dots 实际安装路径，输出差距表与 diff 提案
---

## task

### is

审计 dots 与其运行主机上「供应链加固声明」和「实际生效」之间的差距。候选集来自 depsguard 的支持面，实际范围由 dots 的真实安装路径决定：两者求交，再逐条核到当前二进制。

### is not

不是 depsguard 的复读，也不是「照着表全量补齐」。
不产出代码：不改 dots、不装工具、不发 PR，只出提案。
不判断 CVE，只管「新版本冷却 / 安装脚本 / 来源信任」这类结构控制。

### input

- dots 仓库：`home/base/langs/`、`home/core/audit/`、`.github/`、`.taskfile/`
- 目标主机上实际安装的包管理器（版本与 effective config）
- `https://github.com/arnica/depsguard` 的 README「What gets checked」与「Config file locations」

## rules

### must

1. 候选集取 depsguard README 的 What gets checked（含 renovate / dependabot 两类配置面）；范围 = 该集合 ∩ dots 真实安装路径。禁止把候选集当清单直接补齐。
2. 三个条件同时成立才算「要配」：会从可变版本 registry 取包；上游有原生开关；存在于无人 review 的自动解析路径（`@latest` / `npx` / `install -g`）。
3. 落点按**当前大版本**判定，不按记忆：pnpm ≥11 读 `$XDG_CONFIG_HOME/pnpm/config.yaml`（camelCase），pnpm ≤10 才读 `rc`；位置错等于没配。
4. 每条配置必须给自证命令，以包管理器自己解析出的 effective value 为准；「文件里有这行」不算通过。
5. 开关有最低版本，不满足就报「不支持」，不硬写。自证命令同时是失效信号：大版本升级后先重跑它。
6. depsguard 的表是派生数据且有时效，只当候选集与措辞来源；key 名与最低版本以官方 settings 文档复核。
7. `ignore-scripts` / `strictDepBuilds` 不做全局默认推荐，列为「按项目启用」。
8. 无原生开关的生态（cargo / go / brew / nix）单列，给替代控制（pin 版本 / lock file / flake.lock），不塞进开关表。

### must not

1. 不写文件、不改 dots、不部署；提案止于对话。
2. 不以 depsguard 的表格当当前状态；当前状态只以主机二进制为准。

## workflow

### enumerate

**gate:** 需要审计供应链加固面时；只改单点配置不需要本 prompt。

1. 拉候选集，记下每条的最小版本与落点文件。
2. 扫 dots 的真实安装面（`home/base/langs/`、`home/core/audit/`、`.taskfile/`、`.github/workflows/`），列出实际会执行的安装命令。

### filter

1. 逐生态过三条件，给「配 / 不配 + 依据（`文件:行`）」。
2. 候选集里 dots 没有对应二进制的生态直接标「不适用」，不猜。

### probe

1. 在目标主机取版本与 effective config：

```sh
# 首次使用先确认子命令存在：各包管理器的 config 查询接口随版本变
pnpm config get minimum-release-age
npm  config get min-release-age
yarn config get npmMinimalAgeGate
pip  config list --user
uv   --version   # 无 config 查询子命令，只能弱验证
bun  --version   # 同上
```

2. 无查询子命令的（uv / bun）标「弱验证」：版本 ≥ 门槛 + 配置文件内容，不声称已生效。

### compare

1. 每条 key 归入四态：已生效 / 已声明未生效 / 缺失 / 不支持。
2. 「已声明未生效」优先查落点漂移（大版本换了路径或 key 名），这是最常见成因。

### propose

1. 只出 diff，标落点文件、版本门槛、回滚方式。
2. 无开关的生态写替代控制，不伪造开关。

### verify

1. 对提案里每条「已生效」重跑自证命令；没有自证命令的条目降级为「待验证」。
2. 自证失败的，回到 `compare` 重判，不解释成环境问题。

## output

**交付：** 一张差距表 + 可应用的 diff 提案 + 每条的自证结果。

### struct

- 范围：候选集 / 实际交集 / 排除项及依据
- 差距表：生态 | 开关 | 现状（四态）| 落点 | 门槛 | 证据
- 提案：文件 + diff + 回滚
- 无开关项：生态 | 真实暴露 | 替代控制
