# cgroup 内存压力采样：把 memory.current / memory.events / memory.pressure
# 周期性地写进 journal，供事后复盘。
#
# 背景（LUC-562）：agt 前后三次内存假死，事后的 journal 里只有
# 「零 OOM kill、零 hung task」，没有任何 PSI 曲线，只能靠间接证据反推
# 根因。这个服务补上这一层观测：journald 是 Storage=persistent，
# 重启后数据还在，下次假死可以直接看压力是怎么涨上去的。
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.modules.kernel.memwatch;
in
{
  options.modules.kernel.memwatch = with lib; {
    enable = mkEnableOption "periodic cgroup memory pressure sampling into the journal";

    intervalSec = mkOption {
      type = types.ints.positive;
      default = 30;
      description = "采样间隔（秒）。
        30s 的粒度对 4G 机器足够，一天约 1.4 万行，journal 压力可忽略。";
    };

    cgroups = mkOption {
      type = types.listOf types.str;
      default = [ "user.slice" ];
      description = ''
        要采样的 cgroup v2 路径（相对 /sys/fs/cgroup）。
        路径不存在时该轮跳过，不会报错。
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    systemd.services.memwatch = {
      description = "Sample cgroup memory pressure and events into the journal";
      wantedBy = [ "multi-user.target" ];
      after = [ "systemd-journald.socket" ];

      # 只读 /proc 与 /sys/fs/cgroup，无需任何特权。
      path = [
        pkgs.coreutils
        pkgs.gawk
      ];
      serviceConfig = {
        Type = "simple";
        Restart = "always";
        RestartSec = 10;
        Nice = 10;
        ProtectSystem = "strict";
        ProtectHome = true;
        PrivateTmp = true;
        NoNewPrivileges = true;
        RestrictAddressFamilies = [ "AF_UNIX" ];
      };

      environment = {
        MEMWATCH_CGROUPS = lib.concatStringsSep " " cfg.cgroups;
        MEMWATCH_INTERVAL = toString cfg.intervalSec;
      };

      script = ''
        set -u

        # 每个 cgroup 一行：占用（含 page cache）、swap、节流/OOM 计数、PSI 全停滞。
        cgroup_line() {
          cg=$1
          d=/sys/fs/cgroup/$cg
          [ -r "$d/memory.events" ] || return 0

          cur=$(( $(cat "$d/memory.current") / 1048576 ))
          anon=$(awk '$1 == "anon" { print int($2 / 1048576) }' "$d/memory.stat")
          file=$(awk '$1 == "file" { print int($2 / 1048576) }' "$d/memory.stat")
          swap=$(cat "$d/memory.swap.current" 2>/dev/null || echo 0)
          swap=$(( swap / 1048576 ))
          high=$(awk '$1 == "high" { print $2 }' "$d/memory.events")
          maxev=$(awk '$1 == "max" { print $2 }' "$d/memory.events")
          oomkill=$(awk '$1 == "oom_kill" { print $2 }' "$d/memory.events")
          psi=$(awk '$1 == "full" { sub(/avg10=/, "", $2); print $2 }' "$d/memory.pressure" 2>/dev/null || echo 0)

          echo "memwatch cg=$cg cur=''${cur}M anon=''${anon}M file=''${file}M swap=''${swap}M high=''${high} max=''${maxev} oom_kill=''${oomkill} psi_full_avg10=''${psi}"
        }

        while :; do
          for cg in $MEMWATCH_CGROUPS; do
            cgroup_line "$cg"
          done

          # 全局视角：MemAvailable 决定 earlyoom 是否可能触发。
          avail=$(( $(awk '$1 == "MemAvailable:" { print int($2 / 1024) }' /proc/meminfo) ))
          swapfree=$(( $(awk '$1 == "SwapFree:" { print int($2 / 1024) }' /proc/meminfo) ))
          psi=$(awk '$1 == "full" { sub(/avg10=/, "", $2); print $2 }' /proc/pressure/memory)
          echo "memwatch global avail=''${avail}M swapfree=''${swapfree}M psi_full_avg10=''${psi}"

          sleep "$MEMWATCH_INTERVAL"
        done
      '';
    };
  };
}
