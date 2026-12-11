# Hydra + comin 迁移计划（临时）

> 状态：已实施，待 rollout。完成后删除本文件。
> 范围：nixos-vps-dev / nixos-vps-agt / nixos-vps-rn2。
> 非范围：sm-vps（已 retired，comin 不支持 system-manager）、hm/lightvela（不做 auto）、macos-ws-mba（保持手动）。

## 目标形态

```text
PR ──► GH-hosted runner: flake-check（唯一 GHA 职责，兼做门禁）
push main ──► gate.yml（flake-check 绿 → fast-forward `deploy` 分支）
                    │
                    ▼
        Hydra(dev) 轮询 deploy 分支 → hydraJobs.<host> → 构建 → post-build-hook → niks3
                    │
                    ▼
        comin（dev/agt/rn2，60s）→ 干净 rev eval → nix build（cache 命中）
              → 本机 switch → postDeploymentCommand 健康检查 → 失败回滚并 suspend
```

关键事实（已验证）：

- 干净 commit 的 pure eval 结果 == CI 的 closure（`1mmlanm…` 与线上一致），comin 走 git fetcher 也能拿到精确 generation。
- comin 的换 profile/switch 是本地进程，不受 SSH/tailscaled/runner 重启影响。
- comin **没有自动回滚**，由 `postDeploymentCommand` 健康检查触发回退 + suspend。

## 已定决策

| # | 决策 | 状态 |
|---|---|---|
| D1 | sm 不上（两台均 retired/offline；comin 不支持 system-manager） | 定 |
| D2 | hm 不做 auto | 定 |
| D3 | Hydra 跑在 dev；queue-runner 并发 1 + minimumDiskFree 10 GiB | 定 |
| D4 | 目标机 `max-jobs` 保持默认（cache 命中即可，不强制 0） | 定 |
| D5 | comin 跟 `deploy` 分支，由 gate.yml 在 check 绿后自动 fast-forward | 定 |
| D6 | 只做 switch，不做 boot；内核变更留维护窗口 | 定 |
| D7 | 一次性手动 activation 完成首次切换，之后删旧路径 | 定 |
| D8 | cache 用 niks3（R2 bucket `dots-cache`，签名 key `dots-cache-1`） | 定 |
| D9 | Hydra jobset 引导：一次性幂等 oneshot 走 API（非 declarative） | 定 |

D9 的理由：Hydra 的 declarative project 仍要在 UI/API 配置一次 project 的
declfile/decltype/declvalue，能省的只是「以后改 jobset」。本仓用单个 flake
jobset（`hydraJobs` 覆盖整个 fleet），新增 host 只改 flake，declarative 的增量
收益接近零，却要多维护一个 legacy `ci/jobsets.nix`。

## Phase 与 checklist

### Phase 0 — 计划与密钥

- [x] PLAN.md
- [x] sops 新增 `niks3/api_token`、`niks3/sign_key`、`hydra/admin_password`
- [x] 创建 R2 bucket `dots-cache`
- [x] 生成 cache 签名密钥 `dots-cache-1` 并加入 `lib/nix-cache-settings.nix`
- [x] comin 不需要 deploy key（仓库 public，匿名 clone）

### Phase 1 — build 轨

- [x] `outputs` 增加 `hydraJobs.<host>`（6 台 NixOS 主机，来自 nixosConfigurations）
- [x] `modules/nixos/infra/hydra.nix`：`services.hydra` + 并发 1 + disk 保护 + 幂等 bootstrap
- [x] `modules/nixos/infra/niks3.nix`：R2 + read-proxy + GC 30 天 + 签名
- [x] `lib/nix-cache-settings.nix` 增加 `http://100.101.189.7:5753` + `dots-cache-1` 公钥
- [x] dev 启用 Hydra + niks3
- [x] 验证：三台 toplevel 求值通过；dev toplevel 完整构建成功

### Phase 2 — deploy 轨

- [x] `modules/nixos/infra/comin.nix`：`services.comin`（branch=deploy、poll=60s、exporter 4243）
- [x] 健康检查/回滚脚本（单元 + URL；失败 → `comin suspend` + `nix-env --rollback` + detached switch）
- [x] 三台 host 启用 comin，按机器配置 healthUnits
- [ ] 验证：rn2 上一次真实 switch + 一次故意失败回滚（rollout 阶段做）

### Phase 3 — CI 门禁

- [x] `.github/workflows/gate.yml`：push main → flake-check → FF `deploy`
- [x] 只允许 fast-forward；不可 FF 时失败而非强推
- [x] 保留 `flake-check.yml` / `pre-commit.yml`

### Phase 4 — 移除旧路径

- [x] 删 `.github/workflows/deploy.yml`
- [x] 删 `.taskfile/nix/Taskfile.deploy.yml` 及 Taskfile include
- [x] 删 `modules/nixos/infra/github-runner.nix` + dev 引用 + `outputs` 的 runner eval check
- [x] 删 `test-deploy-auto-deploy-rs` 断言（auto 不再由 deploy-rs 调度）
- [x] README：CICD 表改为 build/cache/CD/deploy/secrets，去掉 Fleets/Stack 标题层级

### Phase 5 — rollout

- [x] 构建全量 closure（三台）
- [x] 手动 activation：rn2 → dev → agt
- [x] 验证 Hydra 首轮 eval + niks3 substitute
- [x] 移除 dev 上的 github-runner（随 activation 一并消失）
- [ ] 观察 1 周（含一次 flake bump）

rollout 中修掉的真实缺陷（详见各 fix commit）：

- niks3 读不到 R2 凭据（user secret 的 owner 不对）
- Hydra 引导脚本用错接口（REST PUT，不是表单 POST）
- healthUnits 与机器实际单元名不符
- tailnet ACL 未放行 5753/3000
- postDeploymentCommand 传了目录而不是可执行文件
- 未启 hydra-builder，导致所有 build `unsupported system type`

端到端验证通过：comin 在 rn2/agt/dev 上各自完成一次真实部署
（commit 998a9aa1），`/run/current-system` 与
`system-profiles/comin` 指向同一个 generation。

## 待办

- rollout 时确认 `comin status` 在 rn2 上的行为
- 确认 Hydra bootstrap 在真实 dev 上能拿到 CSRF 并建出 project/jobset
- 确认 niks3 read-proxy 在 tailnet 内可 substitute

<!-- hydration test: force fresh hydra eval -->
