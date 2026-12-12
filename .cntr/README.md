# .cntr — Compose service inventory

> **单一控制面：Docker Compose。**
> Nix 只负责把 `.cntr` 分发到 `~/.cntr`（`home/core/devops/cntr.nix`），
> 不管理容器生命周期。不要在这里引入 `virtualisation.oci-containers`，
> 除非通过 LUC-515 的 5 项准入测试。

## 日常操作

```bash
# 在 dots 仓库内：task <name>
# 在任意目录（VPS 日常）：task -g <name>（~/.taskfile 由 HM 分发）

# 收敛所有 stack（幂等；先创建 edge 网络；单 stack 失败不阻断其他）
task cntr:reconcile

# 查看运行态
task cntr:status

# 对比 compose 配置与运行容器（config-hash）
task cntr:diff

# 本地验证（不碰 ~/.cntr）
CNTR_DIR=./.cntr CNTR_DRY_RUN=true task cntr:reconcile
```

可用环境变量：

| 变量 | 默认 | 说明 |
|------|------|------|
| `CNTR_DIR` | `~/.cntr` | compose 根目录 |
| `CNTR_ENV_FILE` | `~/.config/cntr/env` | sops 渲染的 compose env；存在才使用 |
| `CNTR_DRY_RUN` | `false` | 只打印将执行的命令 |
| `CNTR_INCLUDE_DEV` | `false` | 包含 `golang` 本地 sandbox |
| `CNTR_STRICT` | `false` | `status`/`diff` 以非零退出码表示漂移 |

`sops` 渲染的 env（`~/.config/cntr/env`）包含：
`DEFAULT_SK`、`GITHUB_TOKEN`、`RESEND_TOKEN`、`EDGE_NETWORK_EXTERNAL=true`。
不在仓库里保存明文。

## 服务登记表

| Stack | 容器 | 入口 | 网络 | 持久化 | 备份 | 更新 |
|-------|------|------|------|--------|------|------|
| `llm` | magpie:latest | `https://llm.lucc.dev`（WebUI `?k=<DEFAULT_SK>` + OpenAI/Anthropic `/v1`，同域）；loopback `127.0.0.1:3431`（web+API）/ `3425`（gateway） | default（无 edge 需求） | `magpie_config` | — | watchtower: magpie |
| `rsshub` | rsshub:latest, browserless:1.43-chrome-stable | `127.0.0.1:1200`；`https://rsshub.lucc.dev`（tailnet） | edge | — | — | watchtower |
| `openlist` | openlistteam/openlist:latest | `127.0.0.1:5244`；`https://as.lucc.dev`（tailnet） | edge | `./data`, `./downloads` | — | watchtower |
| `actions-runner` | myoung34/github-runner:2.338.2 | 无 | default + edge | `runner_data` + `~/.opencli/xiaoyuzhou.json` | — | 手动；**必须**保持 `DISABLE_AUTO_UPDATE` |
| `watchtower` | containrrr/watchtower:latest | 无 | default | `docker.sock` | — | 自身不纳入 allowlist |
| `golang` | 本地 dev sandbox（profiles） | 本地端口 | `golang_backend` | named volumes | — | 不纳入 reconcile（`CNTR_INCLUDE_DEV=true` 才包含） |

> 2026-12-12 LLM stack 迁到 `.cntr/llm`，magpie 成为唯一网关；
> 域名 llm.lucc.dev、API key 不变，WebUI 与 `/v1` 同域。迁移前的 postgres
> 数据卷单独删除（`cntr:reconcile` 不会删卷）。
> 2026-11-16 移除 `cpamp`、`register-lite`（原因见 git history）。
> 需要时从 git history 恢复；`cpamp_data` / `grok2api-data` 卷若仍在磁盘，需单独备份/删除，
> `cntr:reconcile` 不会删卷。

## 边界与约定

- **edge 网络没有 compose owner**：所有 stack 都写 `external: true`，仓库里没有
  `docker network create edge`。`cntr.nu` 会在每次 reconcile 前幂等创建。
- **备份脚本**：`backup-pgsql.nu` 已无消费者（fleet 内已无 postgres）；
  脚本保留在 `.cntr/` 供未来 stack 复用，cron 已从 dev host 移除。
- **watchtower allowlist 是显式的**（`.cntr/watchtower/compose.yml`）：
  `rsshub, openlist, magpie`。新增服务不会自动更新，
  必须显式加白名单。
- **版本策略**：
  - 有状态/入口/CI 关键服务保持 pin：`actions-runner 2.338.2`、
    `postgres:15-alpine`、`browserless:1.43-chrome-stable`。
  - 其余 `latest` 服务交给 watchtower；升级失败时用 `task cntr:diff` 定位。
- **不要在 VPS 上手改 `~/.cntr`**：文件是 nix store 的只读 symlink；
  改仓库 → `nixos-rebuild`/HM switch → `task cntr:reconcile`。

## 为什么不做 Nix oci-containers

结论见 Linear **LUC-515**（含完整分析）。摘要：

- 历史三次 Nix 化（NMDC / dokploy-oci / k3s）都因边界对象回退；
- 现役容器大多 `latest` + watchtower，与 Nix 的 pin/generation 语义冲突；
- "长期使用"判据会选中 caddy/magpie 这两个最难的服务；
- 真正缺的是收敛，不是 lifecycle owner；`cntr:reconcile` 已补上。

若未来要重新评估，先满足 5 项准入测试：连续 6 个月零实质配置变更、单容器或仅
ordering 依赖、镜像已 pin、不使用 compose-only 特性、不碰 edge/caddy/postgres/
watchtower 共享边界。
