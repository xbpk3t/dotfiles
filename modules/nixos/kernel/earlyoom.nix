{
  config,
  lib,
  ...
}:
let
  cfg = config.modules.kernel.earlyoom;
in
{
  options.modules.kernel.earlyoom = {
    enable = lib.mkEnableOption "earlyoom userspace OOM killer";

    # freeMemThreshold / freeSwapThreshold 直接用 nixpkgs services.earlyoom
    # 的选项（默认同为 10），不再另设一层同名包装。

    prefer = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [
        "chromium"
        "chrome"
        "claude"
        "node"
        "MainThread"
        "nix.*"
        "[.]claude-wrapped"
      ];
      description = ''
        Process-name regexes to prefer killing when memory is tight.
        earlyoom matches these against /proc/<pid>/comm only (first 15
        bytes); it does not look at the command line.

        Avoid backslash escapes: nixpkgs passes these through the
        EARLYOOM_ARGS environment string, and systemd's $EARLYOOM_ARGS
        expansion consumes them before earlyoom sees the regex. Use
        character classes (e.g. [.]foo) instead.
      '';
    };

    avoid = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [
        "systemd"
        "sshd"
        "Xvfb"
        "x11vnc"
        "openbox"
      ];
      description = ''
        Process-name regexes to avoid killing, so the box stays reachable.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    # earlyoom 只看全局 /proc/meminfo；cgroup 上限（如 agt 的 user.slice
    # MemoryHigh/MemorySwapMax）造成的 reclaim 假死它看不到——约束在
    # cgroup 内部，全局 MemAvailable 反而被上限留下的余量托住，-m10
    # 永远不触发。LUC-562 的 -s100 只解开了 swap 门槛，RAM 门槛仍不可达。
    # systemd-oomd 按 cgroup PSI（memory.pressure）触发，正好补这个盲区：
    # earlyoom 兜全局耗尽，oomd 兜单个 cgroup 假死，二者覆盖不同失败模式。
    systemd.oomd = {
      enable = true;
      # 给 user.slice / 用户自有 slice 设 ManagedOOMMemoryPressure=kill
      # （nixpkgs 默认 80% 压力、持续 20s）。该开关默认关闭时 oomctl 的
      # 监控列表为空，02b172b5 因此误判 oomd 无用并关掉了它。
      # 触发时 oomd 杀压力最大的叶子 cgroup；agt 上即 herdr 的 hc-hold
      # 服务（所有 Claude 会话同居一个 cgroup，会整组被杀，属预期代价）。
      enableUserSlices = true;
    };

    services.earlyoom = {
      enable = true;
      reportInterval = 0;
      # earlyoom 只匹配 /proc/<pid>/comm，不含路径，锚定首尾即可。
      extraArgs = [
        "--prefer"
        "^(${lib.concatStringsSep "|" cfg.prefer})$"
        "--avoid"
        "^(${lib.concatStringsSep "|" cfg.avoid})$"
      ];
    };
  };
}
