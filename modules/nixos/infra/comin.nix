# comin：pull 模式部署 agent。
#
# Why comin（而不是继续 push）：
#   - 切换由目标机自己的 systemd 进程执行，不在任何 SSH 会话里。因此
#     「deploy 把 runner / tailscaled / sshd 重启掉，导致 activation 半途
#     被 SIGTERM」这个死区从结构上消失。
#   - 它自己处理「执行者被自己重启」：comin.service 设了
#     restartIfChanged = false，并在部署后比对 unit 文件 hash 主动重启。
#   - 保留精确 generation：eval 的是 git+file://<clone>?rev=<sha>，干净树
#     的 pure eval 与 CI 构建出的 closure 相同（已实测）。
#
# 缺口与补偿：comin 没有 rollback（deployLinux 失败只 return err）。这里用
# postDeploymentCommand 做健康检查 + 回退上一代来补。
{
  config,
  hostMeta,
  inputs,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.modules.infra.comin;

  # comin 的 NixOS 模块无条件 import：它内部用 `services.comin.enable`
  # 控制是否生效，而模块级 options 必须在所有 host 上可见（否则 host
  # 写 `modules.infra.comin.enable = false` 也会报 option 不存在）。

  # 部署后健康检查：失败就把 system profile 回退到上一代并重新 switch。
  #
  # 三个关键细节：
  # 1. 回滚后必须 `comin suspend`。comin 每 60s 重新拉取，不暂停的话下一轮
  #    会再次部署同一个坏 commit，形成「部署→回滚→部署」的无限循环。
  #    suspend 状态落在 state_dir，重启 comin 也不会丢；修好后再 resume。
  # 2. switch 用 setsid 脱离 comin 的 cgroup：这次 switch 会重启 comin.service
  #    自己，留在同一会话里会被一起杀掉。
  # 基线单元：这两条挂了机器就失联，健康检查必须覆盖，且 host 无法移除。
  #
  # 刻意在 config 里 `++` 而不是用 option 的 `default`：`types.listOf` 的
  # default 在 host 有定义时会被**整体丢弃**（不是拼接），用 default 表达基线
  # 会让每个声明了 healthUnits 的 host 静默失去基线检查——而「sshd 起不来」
  # 正是最需要回滚的场景。基线在模块里、host 只声明增量，就不可能漏。
  baselineHealthUnits = [
    "sshd.service"
    "tailscaled.service"
  ];
  healthUnits = baselineHealthUnits ++ cfg.extraHealthUnits;

  # 3. `--check` 只报告不动作。这个脚本平时由 comin 调用，但它有副作用
  #    （suspend + 回滚 + 再 switch），手动跑一次就可能把一台健康的机器
  #    回滚掉。排障时必须用 `comin-post-deploy --check`。
  healthCheck = pkgs.writeShellApplication {
    name = "comin-post-deploy";
    runtimeInputs = [
      pkgs.systemd
      pkgs.coreutils
      pkgs.gnugrep
      pkgs.nix
      pkgs.util-linux
    ];
    text = ''
      set -uo pipefail

      # --check：只检查并报告，不回滚、不 suspend。排障专用。
      # 不给这个开关的话，手动执行一次就可能把健康的机器回滚掉。
      check_only=0
      for arg in "$@"; do
        case "$arg" in
          --check) check_only=1 ;;
          *)
            echo "usage: comin-post-deploy [--check]" >&2
            exit 2
            ;;
        esac
      done

      # 只有真正执行过 switch 才检查；test/boot 也会走这里，但目标态不同。
      if [ "$check_only" -eq 0 ] && [ "''${COMIN_STATUS:-}" != "done" ]; then
        echo "comin status=''${COMIN_STATUS:-unknown}, skip health check"
        exit 0
      fi

      failures=""

      check_unit() {
        local unit="$1"
        local state
        # 单元名写错时 `is-active` 也会返回 inactive/unknown，与「真挂了」
        # 长得一样，所以先确认单元确实存在，否则会把配置错误当成部署失败。
        if ! systemctl list-unit-files "$unit" --no-legend 2>/dev/null | grep -q .; then
          failures="$failures $unit=missing"
          return
        fi
        state="$(systemctl is-active "$unit" 2>/dev/null || true)"
        if [ "$state" != "active" ]; then
          failures="$failures $unit=$state"
        fi
      }

      for unit in ${lib.concatStringsSep " " (lib.map lib.escapeShellArg healthUnits)}; do
        check_unit "$unit"
      done

      if [ -z "$failures" ]; then
        echo "post-deploy health check passed (generation ''${COMIN_GENERATION:-?})"
        exit 0
      fi

      echo "post-deploy health check FAILED:$failures" >&2

      if [ "$check_only" -eq 1 ]; then
        echo "--check: 只报告，不回滚（也没有 suspend）" >&2
        exit 1
      fi

      # 先暂停 comin：不暂停的话回滚完它会在下一轮 poll 里再部署同一个 commit。
      ${lib.getExe' cfg.package "comin"} suspend 2>/dev/null || true
      echo "comin suspended; run 'comin resume' after fixing the configuration" >&2

      # 回滚 comin 自己的 profile，不是 /nix/var/nix/profiles/system。
      # comin 用 `nix-env --profile system-profiles/comin --set` 管理代，
      # 它从不写 system 这个 profile（见 internal/profile/profile.go）。
      # 回滚 system 会回到「最后一次 push 模式部署」的上一代，不是本次的上一代。
      profile=/nix/var/nix/profiles/system-profiles/comin
      echo "rolling back $profile" >&2
      # 只有一代时 `nix-env --rollback` 会失败（没有更早的代）。这种场景恰恰
      # 是「首次启用 comin 后的第一次部署失败」——此时 comin profile 只有刚
      # 建的那一代，而 push 模式留下的 system profile 还是好的。若不处理，
      # readlink 会解析回失败的那一代，下面的 switch 变成原地重切，机器停在
      # 坏状态且 comin 已 suspend。
      if nix-env --profile "$profile" --rollback 2>/dev/null; then
        previous="$(readlink -f "$profile")"
      else
        # 兜底用 push 模式留下的 system profile。它冻结在 comin 接管前的那一代
        # （comin 从不写它），所以这里拿到的是「最后一个已知可用状态」。
        previous="$(readlink -f /nix/var/nix/profiles/system 2>/dev/null || true)"
        echo "no earlier comin generation; falling back to system profile" >&2
      fi

      # 兜底也可能落空（profile 不存在 / 悬空）。与其 switch 一个不存在的路径
      # 静默失败，不如明确报出来让人介入。
      if [ -z "$previous" ] || [ ! -x "$previous/bin/switch-to-configuration" ]; then
        echo "FATAL: no usable rollback target (resolved to '$previous')." >&2
        echo "Machine stays on the failed generation and comin is suspended." >&2
        echo "Fix forward or switch manually, then 'comin resume'." >&2
        exit 1
      fi
      echo "rolling back to $previous" >&2

      # 用 setsid 脱离 comin 的 cgroup：这次 switch 会重启 comin.service
      # 自己，留在同一会话里会被一起杀掉。
      setsid --fork "$previous/bin/switch-to-configuration" switch </dev/null >/dev/null 2>&1 || true

      # 非 0 退出让 comin 把这次 deployment 标成 failed，便于在 status 里看到。
      exit 1
    '';
  };
in
{
  imports = [ inputs.comin.nixosModules.comin ];

  options.modules.infra.comin = {
    # 唯一声明点：host meta 的 `deploy.auto`。
    #
    # 刻意不再提供第二个开关——之前 meta 写 `auto = true`、host 文件里再写
    # `comin.enable = true`，两处可以各自被改而互不知情，而 `auto` 当时没有
    # 任何消费方，于是「声明参与自动部署」和「实际启用」会静默脱钩。
    # 现在 `auto` 直接决定这里，声明即行为。
    #
    # `hostMeta` 是原始 meta.nix attrset（见 modules/den/instantiate.nix），
    # 所以用 `or false` 兜底；同一写法在 hosts/_base/nixos-vps 的 nezha 已有先例。
    enable = lib.mkOption {
      type = lib.types.bool;
      default = hostMeta.deploy.auto or false;
      defaultText = lib.literalExpression "hostMeta.deploy.auto or false";
      description = ''
        Pull-mode deployment agent (comin). 默认跟随 host meta 的
        `deploy.auto`——那是「该节点参与自动部署」的唯一声明点，并由
        lib/fleet 的 `test-deploy-auto-only-nixos` 约束（只有 NixOS 节点
        能置 true，因为 comin 只跑在 NixOS 上）。
      '';
    };

    package = lib.mkOption {
      type = lib.types.package;
      default = config.services.comin.package;
      defaultText = lib.literalExpression "config.services.comin.package";
      description = ''
        comin package. Exposed because the health-check script calls
        `comin suspend` and must use the same binary as the service.
      '';
    };

    extraHealthUnits = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      example = [
        "docker.service"
        "sing-box.service"
      ];
      description = ''
        Extra units (beyond the module's fixed baseline: sshd, tailscaled)
        that must be active after a deployment, otherwise the change is
        rolled back. Hosts declare only their own units here.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    services.comin = {
      enable = true;
      hostname = config.networking.hostName;

      remotes = [
        {
          name = "dots";
          url = "https://github.com/xbpk3t/dots";
          branches.main = {
            # per-host tested channel（linyinfeng 的土制 flake channel）：
            # Hydra 在 x86_64-linux.<host> 构建成功后把该 commit 推进到
            # nixos-tested-<host>（modules/nixos/infra/hydra.nix 的 channel
            # hook）。comin 只跟自己的分支，所以：
            #   - 机器永远拿到「已构建成功 + niks3 已缓存」的 revision，
            #     substitute 命中是确定的；
            #   - 单机配置坏了只停滞自己的分支，其余机器照常更新；
            #   - 坏分支在上游修复后无需人工干预即可自愈（health check 的
            #     suspend/rollback 降级为最后防线，不再是唯一防线）。
            name = "nixos-tested-${config.networking.hostName}";
            # 只做 switch：boot 会让内核变更在无人值守时生效，留维护窗口。
            operation = "switch";
          };
          # 每 60s 轮询；失败后无限重试但两次之间等 60s，避免对着坏 commit 空转。
          poller.period = 60;
        }
      ];

      buildAttemptsLimit = 0;
      buildRetryTimer = 60;

      retention = {
        deployment_boot_entry_capacity = 5;
        deployment_successful_capacity = 5;
        deployment_any_capacity = 10;
      };

      # 必须给可执行文件路径：writeShellApplication 的 outPath 是目录，
      # 直接把目录传给 comin 会 fork/exec 一个目录 -> permission denied。
      postDeploymentCommand = lib.getExe healthCheck;

      exporter = {
        listen_address = "127.0.0.1";
        port = 4243;
      };
    };
  };
}
