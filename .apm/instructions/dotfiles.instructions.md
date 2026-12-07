---
description: Dotfiles project rules for NixOS/nix-darwin/home-manager fleet management
applyTo: "**"
---

# Dotfiles Project Rules

## 项目概览

NixOS/nix-darwin/home-manager 的 flake-parts 项目，管理多平台（macOS、NixOS、非 NixOS Debian sm 轨）的 fleet 配置。flake-parts 做模块化编排，部署按 deploy-rs / sm / ansible-hm 三轨拆分，sops-nix 管理密钥。

## 关键命令

所有操作入口为 go-task（`task`）：

```bash
# 部署（三条平台轨道，互不混用）
task nix:deploy            # nixos/darwin，deploy-rs 多选
task nix:deploy:sm         # sm-vps 轨，deploy-rs + sm 后处理（支持 NODE/NODES/多选）
task nix:deploy:hm         # hm-only PA 轨，Ansible 本地 build + activate（支持 NODES/多选）
task nix:rollback          # 回滚当前机器到上一代配置

# Flake 维护
task nix:flake:update      # 更新所有 flake inputs (nix flake update)
task nix:flake:rm          # 移除 flake 包后的清理流程（lock → check → metadata）
task nix:test              # 验证当前 host 配置 (targeted nix eval)
task nix:test:nu-lint      # 用 nu-lint 检查仓库内所有 Nushell 脚本

# SOPS 密钥
task nix:sk:edit           # 编辑加密的 secrets 文件
task nix:sk:view           # 查看 & 验证解密后的 secrets 内容

# Terraform/OpenTofu
task tf:plan               # Terraform plan
task tf:apply              # Terraform apply
task tf:validate           # Terraform validate
```

## what（fleet 事实读取）

### 静态事实（声明 + 派生）

- `task nix:hosts:json`：
- `task nix:hosts:md`：同一份数据的人可读摘要。
- `task nix:hosts:show NODE=<host>`：单节点。
- `task nix:hosts:peers`：声明节点 vs tailscale 实际 peer；按 tailnet 设备名比较
  （`tailscale.hostname`，缺省等于节点名），`globals.tailnet.knownDevices`
  里的手机等设备不算 undeclared。

### 配置层事实（求值后）

- `nix eval --impure --json .#fleetFacts.<host>`：实际 enabled systemd units +
  firewall。只读、惰性；darwin/sm 无对应 option 时为 null。

### 约定

- `comments.notes` 非权威，agent 不得据此做决策。
- `comments.online` 是人工快照，不是实时探针。
- `comments.lifecycle`：`active` / `staging` / `retired`；`retired` 不参与部署。
- `comments.hosting.form`：`physical` / `vm` / `pa`，与 `tailscale.role`
  （网络加入能力）正交；VPS/WSL 都归 `vm`，厂商托管归 `pa`。
- `comments.billing` 仅付费机；`hosting.provider` 是购买/托管渠道。
- `tailscale.hostname` 是 tailnet 设备名（MagicDNS label），不是 OS hostname。
- 未知事实必须显式上报给人，不要猜。


## ADR（架构决策）

架构级改动（flake / lib / hosts / modules/sm / infra / .github/workflows）前，按 `.github/workspace/adr-map.yml` 找到对应 topic，再读取 docs repo 的 record：

```bash
dots adr --from-path <path>          # 单个文件/目录，按 map 解析 L1 topic
dots adr <topic>                     # 显式 topic；裸名默认 infra/nixos
dots adr --list                      # 看 L1 topic 索引
dots adr --check                     # 校验 map 与 L1 覆盖
```

- ADR 里 当前文件注释 > git log > record；record 是**历史决策**，用来提供更多 context 和我的 prefs，不是结论；
- 本次改动产生新决策或反向触发条件 → 在 docs repo 对应 topic 追加 record（date / tpc / des / url）。
- 新增/移动架构目录 → 先更新 `.github/workspace/adr-map.yml` 并跑 `dots adr --check`。
- L1 之外的 home/services：用 `dots adr --pkg <nixpkgs名>`；普通包替换看 git log 即可。

## 代码规范与约定

### Nix 格式化

统一使用 nixfmt 格式化。保持一致性，不要在同一文件中混用风格。

### 模块设计原则

- `modules/nixos/{os,hardware,desktop,infra}` 中的能力型模块只定义 options 和实现本身，不要在角色包装中加 `enable = true`
- 角色是否启用某能力，直接在 `hosts/<family>/<machine>/default.nix` 中声明；自定义参数也直接在 host 层处理
- 遇到容易与上游 NixOS 选项混淆的模块名时，命名要体现语义边界（如区分 systemd watchdog 与 `services.watchdogd`）

### 目录约定

- `hosts/<family>/<machine>/`：每台机器的 identity，包含 `default.nix`（系统配置）和 `home.nix`（用户配置）
- `hosts/_base/<name>/`：类型层/家族层共享配置（system `default.nix` + `home.nix` + 默认 `disko.nix`/`hardware.nix`）
- `pkgs/`：存放自己打包的 nix package

### 通用约定

- 优先使用 `lib.mkDefault` 让值可被覆盖
- 跨平台配置放 `home/base/`，平台特有放 `home/darwin/` 或 `home/nixos/`
- 修改 flake input 后运行 `nix flake lock` 并检查 `flake.lock` 变更

## 工作流与流程

### 部署前检查

1. `task nix:test` — 唯一允许的验证方式，确保当前 host 配置评估通过。严禁执行 `nix flake check`
2. 确认 `flake.lock` 已提交（避免部署未锁定的版本）
3. 按轨道部署：`task nix:deploy`（nixos/darwin）、`task nix:deploy:sm`（sm-vps）、`task nix:deploy:hm`（hm-only PA）

### 测试策略

- `task nix:test` 验证当前 host 的 module evaluation（仅评估，不触发构建/下载）—— 日常唯一允许的验证方式
- `nix flake check`（不加 `--no-build`）仅用于 CI 或提交前的全量 fleet 验证，日常严禁执行
- nix-unit 单测与被测源码同目录（`lib/**/*-test.nix`）；`tests/` 只放跨层契约测试

### 回滚

`task nix:rollback` 自动检测平台（Darwin → `darwin-rebuild --rollback`，Linux → `nixos-cli rollback`）。

## Claude 行为守则

1. **先读 flake.nix**：任何涉及 Nix 配置的修改，先理解 `flake.nix` 的 inputs/outputs 结构
2. **保守改动**：Nix 改动影响面广（可能影响多台机器），修改模块时考虑跨平台兼容性
3. **不自动部署**：绝对不要在未经用户明确确认的情况下执行 `task nix:deploy*` 或任何部署命令
4. **不修改 docs/ 内容**：`docs/` 中的文档由 docs monorepo 管理，dotfiles 侧只读
5. **修改配置后运行检查**：改完 `.nix` 文件后只允许执行 `task nix:test` 验证当前 host 配置（仅评估，不触发构建/下载）。严禁执行 `nix flake check` 或 `task nix:test:full`（后者只在 CI / ≥16G 机器上跑）—— 这会唤醒 nix-daemon 并下载全量依赖，严重影响日常开发
6. **不自动 commit/push**：等待用户确认后再提交
7. **Linear 驱动开发**：开始任务前先检查是否有对应 Linear issue；较大任务先创建 issue 再开工。
8. **issue 状态管理**：开始 → In Progress，阻塞 → comment 说明，完成 → Done + 总结。
9. **分支命名**：`luc-{ISSUE_KEY}-{short-slug}`，PR 标题和 body 包含 issue key 触发自动关联。
