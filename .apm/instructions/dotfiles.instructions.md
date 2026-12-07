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

`dots what` 不做独立 CLI；fleet 事实从仓库侧读取，分两个入口。

### 静态事实（声明 + 派生）

- `task nix:meta:json`：`{ schemaVersion, nodes, deployRoutes, singboxServers, nezha, knownDevices, checks }`。
  `nodes.<host>.comments` 是人工维护的运维元数据。
- `task nix:meta:md`：同一份数据的人可读摘要。
- `task nix:meta:show NODE=<host>`：单节点。
- `task nix:meta:peers`：声明节点 vs tailscale 实际 peer；按 tailnet 设备名比较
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

## 架构与重要决策

### Flake 通道策略

主仓默认跟随 `nixpkgs-unstable`；公网 VPS 可通过 host metadata 的 `nixpkgsChannel = "stable"` 切到 `nixpkgs-stable`。channel 选择只发生在 host 边界，不引入全局双通道抽象。

### 分层结构

```text
hosts/<family>/<machine>/  # 机器 identity：meta.nix (跨机事实) + default.nix (系统) + home.nix (用户)
hosts/<family>/            # 家族命名空间：只放 machine 子目录；节点永远在 leaf，名字 = <family>-<machine>
hosts/_base/<name>/        # 共享层（类型层/家族层）：default.nix + home.nix + 默认 disko/hardware，不进 hostname
home/base/             # 跨平台共享的用户 app 配置 (AI/desktop/devops/infra/langs/ms/os/works 等)
home/core/             # 更底层/通用的用户配置 (shell/devops/infra/audit)
home/darwin/           # macOS 专属 home-manager 配置
home/nixos/            # NixOS 专属 home-manager 配置
modules/nixos/os/       # OS 底座能力（内核参数/内存/日志/会话/时间/用户/加固）
modules/nixos/hardware/ # 硬件能力（有这个硬件才成立，如蓝牙）
modules/nixos/desktop/ # 桌面能力
modules/nixos/infra/   # 跨机基础设施能力
modules/darwin/        # nix-darwin 系统模块
modules/sm/            # 非 NixOS system-manager 模块
lib/                   # Nix helper 函数库
pkgs/                  # 自定义 nix 包
outputs/               # flake-parts 装配；host 输出由 lib/mkHost 生成
lib/fleet/             # 扫描 hosts/**/meta.nix，派生节点名与跨机拓扑
```

### home/base vs home/core 的分层原因

- `home/base/`：按功能分类的大类 app 配置（AI、desktop、devops、infra、langs、ms、os、works 等），跨平台共享
- `home/core/`：更核心/通用的配置，如 shell、devops 和 infra 基础工具，也是跨平台但更偏底层

### 部署三轨（deploy-rs / sm / ansible-hm）

从 colmena 迁移到 deploy-rs，原因：colmena 不支持 multi-profile（Darwin 和 NixOS 需要不同部署工具），deploy-rs 统一了所有 profile 的部署流程。部署使用 `--impure` 评估以兼容当前 working tree（仓库内存在未 track 的源码目录时 pure evaluation 会失败）。

入口按平台轨道拆分，互不混用：

- `task nix:deploy`：nixos + darwin，deploy-rs 多选；
- `task nix:deploy:sm`：sm-vps，deploy-rs + sm 专属后处理（zsh shell、drop-in reload）；
- `task nix:deploy:hm`：hm-only PA，Ansible 本地 nix-portable build + activate。

`lib/fleet` 为每个节点派生 `deployDriver` / `kind`，并通过 flake `.#deployRoutes` 发布：带 `deploy` 块的 nixos/darwin/sm 节点走 `deploy-rs`；`kind = "home"` 的厂商托管 PA 走 `ansible-hm`（不产出 `deploy.nodes`）。三条 track task 从 `.#deployRoutes` 过滤节点，新增同类 hm 节点只需 `hosts/hm/<name>/`，无需改 Taskfile 或 Ansible inventory。

### 密钥管理

- **sops-nix**：系统/用户级密钥（age key），配置文件在 `secrets/`
- **SOPS**：`secrets/` 下的加密文件，按 key 粒度解密后由 sops-nix 注入
- `.sops.yaml` 定义加密规则，按路径正则分流

## ADR（架构决策）

架构级改动（flake / lib / hosts / modules/sm / infra / .github/workflows）前，按 `.github/workspace/adr-map.yml` 找到对应 topic，再读取 docs repo 的 record：

```bash
dots adr --from-path <path>          # 单个文件/目录，按 map 解析 L1 topic
dots adr <topic>                     # 显式 topic；裸名默认 infra/nixos
dots adr --list                      # 看 L1 topic 索引
dots adr --check                     # 校验 map 与 L1 覆盖
```

- record 是**历史决策**，不是结论；结合当前文件注释、git log 一起判断。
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
- `compound/`：沉淀已解决问题和可复用实践（不在本仓库，在 docs monorepo 侧）
- `docs/` 中的文档只读，不随意修改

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

## 其他提醒

- **OCR（open-code-review）的项目配置在 `.opencodereview/`**：
  - `rule.json` 是按文件路径生效的评审规则（`ocr rules check <path>` 可验证），把本仓常见的误判模式（上游 option 是否存在、Nix 属性书写顺序、den 语义、HM 合并语义）写成了硬约束。**改仓库约定时同步改这里。**

  - `background.md` 是 review 的默认上下文（≤2000 字符最佳，硬上限 8000），描述仓库结构、三轨部署和判断约定。

  - OCR **不读** `AGENTS.md` / `CLAUDE.md`，只认 `--background-file`、`.opencodereview/rule.json` 和 `--rule`。跑法：

    ```bash
    ocr review --from main --to <branch> -B .opencodereview/background.md \
      --effort medium --timeout 30 --concurrency 4
    ```

  - OCR 的 `file_read` 读不到 `/nix/store` 和上游输入（range 模式只读 git blob），所以「option 不存在」类结论必须以 `flake.lock` 锁定的源码为准，不要直接采信。
- **SOPS 安全**：`secrets/` 包含加密密钥，永远不要尝试解密后明文提交。检查 diff 时确认只有密文变更
- **Impure 评估**：部署和部分 eval 命令需要 `--impure`，因为仓库中存在未 track 的源码目录会阻断 pure flake evaluation。这是有意为之，不要尝试"修复"
- **跨平台注意**：macOS 用 `nix-darwin`，NixOS 用 `nixosSystem`，非 NixOS Debian 用 `system-manager`（sm 轨）。同一份 home-manager 配置在不同平台上可能有不同的可用包集合
- **`hosts/<family>/<machine>/` 是机器的 identity**：新增机器时在已有家族下建 machine 目录（或先建新家族目录），包含 `meta.nix`（跨机事实）、`default.nix`（系统级）和 `home.nix`（用户级）；节点名 = `<family>-<machine>`，`lib/fleet` 自动发现，无需手动注册 flake outputs。目录约定是强制的：顶层目录不许有 `meta.nix`，家族目录里除 `_` 前缀外只允许节点目录，共享层一律放 `hosts/_base/`
- **flake.lock 是部署的关键契约**：它锁定了所有 inputs 的版本，部署到任何机器都使用同一份 lock，保证 fleet 一致性
