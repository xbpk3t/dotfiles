# NOTE(2026-12 CR)：这是 C 方案的**第一段**，不是完整实现。原计划三段是：
#   ① host 侧扫描 + 本地 JSON（本文件，已实现）
#   ② JSON 集中：Hydra 只做构建/分发，报告要经对象存储/rclone 汇总（未实现，等 64G homelab）
#   ③ dashboard 聚合看全貌（未实现）
# 所以现在你只能在本机看 ~/.local/state/stray-bins.json，跨机要自己 ssh 过去看。
# 代价：每次 switch 的 activation 多跑一次 find+jq（4 个目录，非递归，几十毫秒）。
# 觉得吵或嫌慢就在 host 层关掉：modules.audit.stray-bins.enable = lib.mkForce false;
# 先留着是因为它现在是唯一能告警「有东西绕过 Nix 进步 PATH」的机制。
#
# stray-bins 漂移检测（CHANGES-TODO T22，C 方案）。
#
# ── 解决什么 ────────────────────────────────────────────────────────────────
# `curl | sh` 安装器、`npm install -g`、`go install`、`pipx`、`mise` 都会往
# ~/.local/bin、~/go/bin 写东西，这些写入**不受 Nix 管**。时间一长，机器上就
# 堆着一批「谁装的、什么时候装的、能不能删」都不知道的命令。
#
# ── 为什么不是「只打 warning」───────────────────────────────────────────────
# babarot 原方案每次 switch 逐条 warnEcho。问题是：warning 会变成没人读的
# noise，而且它只有一个白名单，没有「我知道但暂时不管」这一层。
#
# 本实现（C 方案）：
#   1. activation 里**只打一行摘要**，全量写 ~/.local/state/stray-bins.json
#   2. 两层 escape hatch，语义分开：
#        knownBins     = 预期存在（比如手工装的 claude）→ 不算 stray
#        ignoreGlobs   = 知道它是 stray，但暂时不处理 → 仍记入 JSON，只是不计数
#   3. JSON 是稳定的 collect 单元：将来 homelab/Hydra 到位后由 host 侧产出、
#      中心聚合，不需要改这个模块的扫描逻辑（现在只落本地，不上传）
#
# ── 为什么在 home 层而不是 modules/nixos ────────────────────────────────────
# 扫描目标是**用户目录**（$HOME/.local/bin 等），只有 home-manager 拿得到
# 用户 home 和 activation 钩子。modules/nixos/ 是 NixOS 系统层。
#
# ── 判断层的边界 ────────────────────────────────────────────────────────────
# 这里只做「机器可判定」的部分：目录里有哪个文件、是不是软链、软链指向哪。
# 「这个命令该不该纳管」「这个文件是配置还是状态」需要人/LLM 判断，留给
# nix-um 那类周期巡检，不硬编码进脚本。
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.modules.audit.stray-bins;

  # 扫描目录。相对 $HOME。
  defaultDirs = [
    ".local/bin"
    "go/bin"
    ".cargo/bin"
    ".bun/bin"
  ];

  # JSON 落在 XDG state，不进 repo。
  stateFile = "${config.xdg.stateHome}/stray-bins.json";
in
{
  options.modules.audit.stray-bins = {
    enable = lib.mkEnableOption "stray-bins drift audit (one-line summary + JSON report)";

    dirs = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = defaultDirs;
      description = ''
        Directories to scan, relative to $HOME. Non-existent dirs are skipped
        silently — a host without ~/go/bin is normal, not an error.
      '';
    };

    knownBins = lib.mkOption {
      type = lib.types.attrsOf (lib.types.listOf lib.types.str);
      default = { };
      example = {
        ".local/bin" = [
          "claude"
          "uv"
        ];
      };
      description = ''
        Per-directory allowlist of binaries expected to be there. Anything not
        listed is reported as a stray. Keep this for things you install by hand
        on purpose.
      '';
    };

    ignoreGlobs = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      example = [ "terraform-provider-*" ];
      description = ''
        Glob patterns for strays you know about but are not dealing with yet.
        They still appear in the JSON (with "ignored": true) so the record stays
        honest, but they are excluded from the summary count.

        Keep this separate from knownBins: knownBins means "expected", this
        means "known problem, deferred". Mixing them permanently mutes noise.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    # 脚本走 writeShellApplication：自带 shellcheck（nix build 时就会跑），
    # 比手写多行 '' 字符串更安全。
    home.activation.strayBins = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      run ${
        lib.getExe (
          pkgs.writeShellApplication {
            name = "stray-bins-audit";
            runtimeInputs = [
              pkgs.coreutils
              pkgs.findutils
              pkgs.jq
            ];
            text = ''
              # writeShellApplication 会注入 errexit；审计脚本绝不能因为
              # find 读到不可读目录（退出码非 0）就让 home-manager switch 失败。
              # 显式关掉 errexit，并让末尾的汇总分支兜住所有失败。
              set +o errexit
              set -uo pipefail

              home="''${HOME:?}"
              out="${stateFile}"
              mkdir -p "$(dirname "$out")" || exit 0

              # knownBins / ignoreGlobs 用 JSON 传进来。用 escapeShellArg 包一层，
              # 避免 bin 名或 glob 里出现单引号时提前闭合 shell 字符串。
              known=${lib.escapeShellArg (builtins.toJSON cfg.knownBins)}
              ignore=${lib.escapeShellArg (builtins.toJSON cfg.ignoreGlobs)}

              # 每条记录：{dir, name, kind, target, ignored}
              # kind: symlink | file | broken
              report=$(
                for dir in ${lib.escapeShellArgs cfg.dirs}; do
                  abs="$home/$dir"
                  [ -d "$abs" ] || continue

                  # 每个目录只展开一次白名单/忽略表，避免对目录里每个文件
                  # 都重新 fork 一次 jq。
                  known_here=()
                  while IFS= read -r k; do
                    [ -n "$k" ] && known_here+=("$k")
                  done < <(jq -r --arg d "$dir" '.[$d] // [] | .[]' <<<"$known")
                  ignore_here=()
                  while IFS= read -r pat; do
                    [ -n "$pat" ] && ignore_here+=("$pat")
                  done < <(jq -r '.[]' <<<"$ignore")

                  # 只扫目录第一层的条目；不递归。括号不能省：find 的 -o 优先级比
                  # 隐式 -a 低，漏括号会让 -maxdepth 只作用于最后一个分支。
                  find "$abs" -maxdepth 1 -mindepth 1 \( -type f -o -type l \) 2>/dev/null |
                  while IFS= read -r path; do
                    name=$(basename "$path")
                    if [ -L "$path" ]; then
                      target=$(readlink -f "$path" 2>/dev/null || true)
                      if [ -e "$path" ]; then kind=symlink; else kind=broken; fi
                    else
                      target=""
                      kind="file"
                    fi

                    # 白名单命中 → 直接跳过，不写进报告。
                    whitelisted=false
                    for k in "''${known_here[@]}"; do
                      if [ "$k" = "$name" ]; then whitelisted=true; break; fi
                    done
                    [ "$whitelisted" = true ] && continue

                    # ignoreGlobs 命中 → 记录但标记 ignored。
                    ignored="false"
                    for pat in "''${ignore_here[@]}"; do
                      # shellcheck disable=SC2254  # 需要 glob 语义
                      case "$name" in $pat) ignored="true"; break ;; esac
                    done

                    jq -nc \
                      --arg dir "$dir" --arg name "$name" --arg kind "$kind" \
                      --arg target "$target" --argjson ignored "$ignored" \
                      '{dir:$dir,name:$name,kind:$kind,target:$target,ignored:$ignored}'
                  done
                done
              )

              # 汇总成一个 JSON 数组；空报告也写，保证文件始终存在且格式稳定。
              jq -s '.' <<<"''${report:-}" >"$out" 2>/dev/null || printf '[]\n' >"$out"

              total=$(jq 'length' "$out")
              active=$(jq '[.[] | select(.ignored == false)] | length' "$out")

              if [ "$total" -eq 0 ]; then
                echo "stray-bins: clean"
              else
                echo "stray-bins: $active new, $((total - active)) ignored; see $out"
              fi
              # 审计是 best-effort：任何路径都不要让 activation 失败。
              exit 0
            '';
          }
        )
      }
    '';
  };
}
