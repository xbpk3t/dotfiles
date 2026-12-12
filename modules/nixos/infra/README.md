# 部署链路

NixOS VPS（dev / agt / rn2）的配置从 `main` 自动流到线上，中间不经过任何 SSH 会话。

```text
push main
  └─ gate.yml           flake-check + topology eval
       └─ fast-forward `deploy`（只允许 FF）
            ├─ Hydra(dev)   轮询 deploy，120s → build hydraJobs.<host>
            │                  └─ post-build-hook → niks3（R2）
            └─ comin(各机)  轮询 deploy，60s → 本机 eval rev → nix build → switch
                               └─ postDeploymentCommand：健康检查，失败回滚
```

Hydra 与 comin 之间没有同步：两者各自跟随 `deploy` 分支。cache 冷时 comin 可能先于 Hydra 完成构建，此时它在本机构建（见「故障处理」）。

## 组件边界

| 组件 | 只做 | 不做 |
|---|---|---|
| Hydra | 构建 `hydraJobs`，推产物到 niks3 | 不接触目标机 |
| niks3 | 存 NAR/narinfo，签名，read proxy | 不构建，不部署 |
| comin | 在本机 eval + 替换 + switch | 不构建上游产物（cache 缺失时才本地构建） |

切分的理由：每一环都可以独立失败且不互相污染。构建机挂了只是部署变慢（退回本机构建），cache 挂了只是失去加速，部署 agent 挂了不影响前两者。

**为什么不再 push。** deploy-rs 的 magic rollback 依赖 activation 进程存活到「确认」那一刻。deploy 会重启 runner / tailscaled / sshd，systemd 杀掉 SSH 会话时，会话里的 watchdog 一起死：既没人确认，也没人回滚，机器停在旧代与新代之间的未定义状态。comin 把执行者换成目标机自己的 systemd 进程，这个死区从结构上消失——切换中途 comin 被杀，下次启动只会看到「上一次 deployment 未完成」，标 failed 后重新来一遍。

## 日常操作

**上线一次配置**：照常 push `main`。gate 绿之前不会有任何机器动；gate 失败就停在 CI，`deploy` 分支不动。合并后等一个 comin 轮询周期（≤60s）加构建时间。

**看某台机器部署到哪了**（在目标机上，或 `ssh <host> comin ...`）：

- `comin status` — 最近一次 deployment 的 commit、状态、outpath；末尾标记是否需要重启。
- `comin watch` — TUI，实时看 fetch → eval → build → deploy 的阶段推进，排障首选。
- `comin deployment list` — 历史，含每次的 commit 与成败。
- `curl -s 127.0.0.1:4243/metrics` — `comin_last_{fetch,eval,build,deployment}_failed`、`comin_deployment_info{commit_id,status}`、`comin_need_to_reboot`。exporter 只监听 loopback，目前没有 Prometheus 抓取。

**地址**：Hydra UI 是 `http://100.101.189.7:3000`，cache 是 `http://100.101.189.7:5753`。两个都只在 tailnet 内可达（防火墙只放行 `tailscale0`，ACL 只放行 `tag:vps`/`tag:ws`）。

用 tailnet IP 而不是域名，是刻意的：substituter 在每台机器每次 nix 操作的关键路径上，多一条 DNS 依赖就多一种失效模式。实测过一次代价——record 变更后，agt 的 mihomo 把旧答案持久化在 `/var/lib/mihomo/cache.db`，清 systemd-resolved 缓存、调 mihomo 的 flush API、甚至重启进程都不够，必须删掉那个文件；同期 dev/rn2 立刻恢复。

IP 本身仍是 SSOT：来自 `lib/fleet`（最终是 `hosts/nixos-vps/dev/meta.nix` 的 `tailscale.ip`），换机器/换 IP 只改一处，不会散落到客户端配置。端口同理，见 `lib/infra-ports.nix`。

**Hydra**：jobset `dots/dots-deploy`。`listenHost` 绑 `0.0.0.0`，访问控制交给防火墙 `tailscale0` 规则，和 Nezha/sing-box 同一做法；公网接口不开。

**手动触发一次拉取**：

```text
comin fetch                      # 立即 fetch；有新 commit 就照常构建部署
comin deployment submit-latest   # 重跑最近一次 deployment（同 commit 也强制重来）
```

**临时阻止某台机器部署**：用 `comin suspend`，不要 `systemctl stop comin`。suspend 让正在跑的 deployment 跑完、之后不再 build/deploy，状态写进 `/var/lib/comin/store.json`，重启 comin 也保持；`comin resume` 恢复。`systemctl stop` 会在 switch 中途杀进程，正是这条链路要避免的情况。

一个已知瑕疵：重启后 deployer 恢复挂起状态，但 manager 的挂起标志不恢复，此时 `comin resume` 会报 `the manager is not suspended`。先 `comin suspend` 再 `comin resume` 即可解除。

## 手动部署与签名

正常路径不需要人动手：push `main` → gate → comin。只有首次激活、或链路本身坏了才需要手动把一台机器的 closure 推上去。

`require-sigs = true`（`hosts/_base/nixos-vps`）意味着**目标机只接受带签名的路径**。本机 `nix build` 出来的路径没有签名，所以 `nix copy --to ssh-ng://...` 会被目标机拒绝：

```text
error: cannot add path '...' because it lacks a signature by a trusted key
```

**不要**为此关掉 `require-sigs`，也**不要**把签名私钥下发到开发机。正确做法是让路径经过 niks3——**签名发生在服务端**，私钥只存在于 dev 上的 `niks3` 用户（`sops.secrets.NIKS3_SIGN_KEY`），客户端推上去就自动带上 `dots-cache-1` 签名：

```bash
# 1. 在任意有 flake 的机器上构建
nix build .#nixosConfigurations.nixos-vps-agt.config.system.build.toplevel

# 2. 推到 niks3（服务端签名）
sops -d --extract '["niks3"]["api_token"]' secrets/secrets.yaml > /tmp/niks3-token
chmod 600 /tmp/niks3-token
niks3 push --server-url http://100.101.189.7:5753 \
  --auth-token-path /tmp/niks3-token \
  "$(nix build --no-link --print-out-paths .#nixosConfigurations.nixos-vps-agt.config.system.build.toplevel)"
rm -f /tmp/niks3-token

# 3. 目标机正常 switch；它的 substituter 里已有这个地址，
#    需要时会自动拉取（已签名，通过 require-sigs）
```

验签：

```bash
nix path-info --store http://100.101.189.7:5753 <path> --json | grep -o 'signatures":\[[^]]*\]'
# ["dots-cache-1:..."]
```

真要在紧急情况下绕过（例如 niks3 本身挂了），只有 `nix copy --no-check-sigs`——显式、一次性、且会在 shell history 里留下痕迹，比全局关掉校验好。

为什么这条链路天然一致：dev 的 Hydra 构建完由 post-build-hook 推 niks3（服务端签名），agt/rn2 的 comin 从 niks3 substitute，**没有任何一步产生无签名路径**。`require-sigs = true` 在稳态下零成本，只在手动 `nix copy` 时才需要上面这套绕行。

## 故障处理

**cache 不可达（niks3 挂了 / 不在 tailnet）**。substituter 只是优先路径，miss 后本机构建：agt/rn2 是 `max-jobs = 1`，1 GiB 机器上遇到大件很可能 OOM。构建失败则 comin 每 60s 重试，`buildAttemptsLimit = 0` 表示不限次数——它会一直等 cache 或资源恢复，不会切到一半。代价是这段时间机器停在旧代，`comin status` 显示 build 失败。

**部署后健康检查失败**。`postDeploymentCommand` 检查本机 `healthUnits`（sshd、tailscaled 是基线；dev 加 docker/sing-box/nezha/tailscale-serve，agt 加 sing-box/nezha/derper，rn2 加 docker/sing-box/nezha）与 `healthUrls`，任一不满足就 `comin suspend` → 回滚 comin 自己的 profile → 用 `setsid` 脱离 comin 的 cgroup 执行上一代的 `switch-to-configuration switch`。回滚由本机进程执行，不依赖 SSH 或网络，所以「sshd 起不来」这类故障也能回退。journal 里搜 `health check FAILED` 看具体是哪个 unit/URL。

**手动排障时用 `--check`。** 这个脚本有副作用（suspend + 回滚 profile + 重新 switch），不带参数直接跑一次就可能把健康的机器回滚掉——它只在 `COMIN_STATUS=done` 时才真正检查，而那个变量只有 comin 会设。排障要的是「现在到底过不过」：

```bash
# 从运行中的 config 里取出脚本路径，避免 glob 撞上旧 generation 的脚本
cfg=$(systemctl cat comin | grep -o '/nix/store/[a-z0-9]*-comin.yaml' | head -1)
script=$(grep post_deployment_command "$cfg" | awk '{print $2}')
"$script" --check      # 只报告，exit 0/1，不回滚
```

两个容易误判的点：

- 这次 deployment 在 comin 的 store 里仍记为 `done`——状态在 post 命令之前落盘，回滚只体现在 profile 和 journal。因为已经 suspend，comin 不会自动重试同一 commit；**修完先 `comin resume` 再推新 commit**。
- 回滚目标是 comin 自己的 profile（`/nix/var/nix/profiles/system-profiles/comin`），不是 `/nix/var/nix/profiles/system`。后者只有 nixos-rebuild / deploy-rs 会写，comin 接管后它冻结；回滚它只会回到「最后一次 push 模式部署」的上一代。

**switch 本身失败**（eval 过了但激活报错）。健康检查直接跳过——它只在 `COMIN_STATUS=done` 时执行。此时不要假设机器还在旧系统：activation 脚本最后一步是无条件把 `/run/current-system` 指向新代，前面 snippet 失败也照切，所以可能停在半切换状态。处理：看 `journalctl -u comin` 的 activation 输出，修好后推新 commit 重新部署。

**`deploy` 分支被 force-push**。comin 拒绝把非 fast-forward 的 head 当作新配置，fetch 报 `this branch has been hard reset`，机器保持当前代不动。恢复方式是把 `deploy` 指回包含「上次部署 commit」的后代：

```text
git push --force-with-lease origin main:deploy
comin fetch        # 各机下一次轮询自动恢复
```

若 `main` 本身被改写、找不到这样的后代，comin 会一直拒绝。最后手段是在目标机上停 comin、删 `/var/lib/comin/store.json`（丢失 deployment 历史，重启后按当前 booted/current 重建 dummy 记录），再启动。

**Hydra 磁盘满**。`minimumDiskFree = 10 GiB`，低于阈值时 evaluator 和 queue-runner 停止调度，构建排队但不开始，不会把 `/nix` 写爆。`df -h /nix` 确认后 `nix-collect-garbage -d`。注意 nix 自己的 `min-free`（2 GiB）只在构建过程中触发 GC；Hydra 空闲时磁盘不会自己回升，得手动收。

## 已知限制

- **comin 跟随分支，不跟 pin**。它每次拿到 `deploy` 的当前 head，eval 的是精确 rev，所以同一 commit 的产物可复现；但没有「先 pin 再 realise」的能力，仍要在目标机跑一次 eval。等 nlewo/comin#207。
- **只有 switch，没有 boot**。内核与 initrd 变更不会在无人值守时生效，`comin status` 会标 need-to-reboot，`comin_need_to_reboot` 为 1。这类变更要留维护窗口手动重启。
- **sm / hm / darwin 不走这条链路**。`hydraJobs` 只收 `nixosConfigurations`，comin 只认 NixOS；home-manager、system-manager、macOS 仍走各自的手动路径。
