---
role: atom
desc: 定期巡检本地未纳管配置（Unified Management），产出 P0/P1 两档分级清单；可手动触发的周期任务
---

## task

### is

对本地配置路径做纳管（Unified Management）差距巡检：找出「应该被 nix 纳管、但还没被纳管」的未纳管配置文件，按两档分级输出清单。

### is not

runtime / state / secret / 已纳管 不在输出中（它们是过滤依据，不是候选）；不写代码 / 不改配置 / 不自动拆 issue / 不做清理。

### input

- 无；直接在当前机器上盘点。

## rules

### must

1. 路径/文件名以官方文档为准。
2. 已有模块的双轨优先于新开模块（修双轨并入已有模块，而非新建模块）。
3. secret 一律走 sops（不进 nix store 明文）。
4. 双轨文件即使无泄漏也标 P0（「以为管好了」的时差陷阱）。
5. 分类前 peek 文件内容防误判（head/file 确认无 secret；含 secret 升 P0）。
6. 级别定义：P0 = 该进且有害（泄漏/双轨/明文），要动，拆 follow-up issue；P1 = 该进但无害（纯配置、无泄漏），低风险该进但不急。

### must not

1. 禁止把 runtime/state/secret 当候选。
2. 禁止不跑命令只臆测基准值。

## workflow

### scan scope

1. 直接跑 shell 盘点以下目录，列出其中出现的实体（点文件 / 子目录）：软链 → 已纳管（不进候选）；普通文件/目录 → 候选。
2. 软链目标在 nix store（含 -home-manager-files）或 sops rendered → 已纳管；软链到非 store（如 `~/Desktop/dots`）→ 仍是候选（不受 nix 收敛控制）。
3. 候选目录必须递归 `find <candidate> -type f`；目录级 `ls -la` 会把混合态误判为纳管。
4. 候选过多（>20 个 real file / non-store symlink）时：优先检查 secret 高发区（`~/.ssh`、`~/.gnupg`、`~/.aws`、`~/.config/sops`）与 P0 风险高发区（secret 目录、双轨文件名、工具配置目录、指向 git repo 的软链），其余跳过待下次。
5. 执行以下命令：

```bash
find ~ -maxdepth 1 -name '.*' -not -name '.DS_Store' 2>/dev/null   # $HOME 顶层
find ~/.config -maxdepth 1 -mindepth 1 2>/dev/null                  # ~/.config 子目录
find ~/.local/share -maxdepth 1 -mindepth 1 2>/dev/null             # 应用数据（多数 runtime/state）
find ~/.local/state -maxdepth 1 -mindepth 1 2>/dev/null             # 状态
find ~/Library/Application\\ Support -maxdepth 1 -mindepth 1 2>/dev/null  # macOS 应用数据
```

6. 明确不扫：`/var/lib/`、`/run/secrets/`（daemon/secret 层）；`.cache`、`.npm`、`.cargo`、`.bun`、`.pip` 等可再生包缓存；session/history/DB/socket（`~/.claude/history`、`.zsh_history`、`*.sqlite`、`.local/state` 内 runtime 文件）。

### criteria

**gate:** 候选列表已分出。

1. 先确定当前 HM generation（后续查收敛的基准）：`readlink ~/.zshrc` → `/nix/store/...-home-manager-files/.zshrc`，该 store 路径即当前 generation 的 hm-files。
2. 对每个候选路径执行三查（每查都给出可直接执行的命令，不得臆测基准值）：
   1. 查声明：是否有对应 nix 模块 / HM option？
      - 先 `ls -la <path>` 看是否已软链（已软链 → 声明必然有，查落盘/收敛即可）。
      - 未软链 → 用文件名 stem grep（nix 里路径常拼接）：`grep -r "<stem>" ~/Desktop/dots/home/base/`。
   2. 查落盘：`ls -la <path>` 是否为软链？链尾在哪？
      - `readlink <path>`：在 nix store 或 sops rendered 都算合法纳管。
      - ⚠️ 链尾在 `~/Desktop/dots/` / `~/Documents/` 等非 store 本地路径 → 不算合法纳管形态，标为弱收敛或未纳管。
   3. 查收敛：候选文件的软链目标是否属于当前 generation 的 hm-files？
      - 对软链候选：`readlink <path>` 的 store 片段，与 `readlink ~/.zshrc` 的 store 片段对比——一致 → 收敛；不一致 → 收敛失败。
      - 对 sops 渲染候选：`stat -f "%Sm" <path>` mtime 是否晚于最近一次 activate。
3. 三查全过 → 已在 nix（不在输出中）；声明有但不落盘/不收敛 → 弱收敛 → 标 P0。

### qa boundary

**gate:** 用户在中途追问某路径。

1. 归类：runtime/state/history/DB/cache/socket → 不是配置；secret 明文 → sops 管道基础设施；已纳管 → 不输出；未纳管配置 → 按三查分 P0/P1。
2. 回答：一句话结论 + 理由；只分类不跑命令、只归因不补测试、只给建议模板不写具体步骤。

### verify

- [ ] 所有 P0 项都有拆 issue 建议？
- [ ] 所有 P1 项都有纳管建议？
- [ ] 没把 runtime/state/secret 当候选？
- [ ] 级别只有 P0/P1 两种？

## output

**交付：** P0/P1 两档未纳管配置清单。

### template

```markdown
# nix-um 巡检结果

## P0

### <路径>
- 现状：<一句话实态>
- 判断依据：<三查摘要 + 定性结论>
- 建议动作：<下一步>

## P1

### <路径>
- 现状：...
- 判断依据：...
- 建议动作：...
```
