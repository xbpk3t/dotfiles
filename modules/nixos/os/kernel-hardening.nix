# 内核加固基线。
#
# ⚠ 为什么这里用 `boot.kernel.sysctl = lib.mkForce { ... }`（整集赋值）而不是
# 逐 key 赋值：modules/nixos/os/sysctl.nix:86 对整个 `boot.kernel.sysctl`
# attrset 用了 `mkForce`。模块系统的优先级是「整个定义」级别的，不是按 key：
# 逐 key 的普通赋值（priority 100）会被那个整集 mkForce（priority 50）整体
# 覆盖掉，且**不报错**。实测（nixos-vps-dev）：
#   { boot.kernel.sysctl."kernel.yama.ptrace_scope" = 1; }  → 结果里没有这个 key
# 而两处都用 mkForce 时，两个 attrset 会正常合并（实测通过）。
# 所以本文件与 sysctl.nix 一样用整集 mkForce。
#
# ⚠ 同一个 key 在两个 mkForce 里各写一次会报 "defined multiple times"。
# sysctl.nix 已经声明了 kernel.kptr_restrict / kernel.dmesg_restrict /
# kernel.perf_event_paranoid / kernel.randomize_va_space，所以本文件
# **一个都不重复声明**。
#
# 其中 kernel.kptr_restrict 由 sysctl.nix 固定为 1，这里刻意不改成 2：
# 值为 2 时，perf/BPF 采样记录到的内核地址会被抹掉，采出来的 profile 直接
# 不可用，而且事后无法恢复（信息在采样那一刻就没了）。VPS 同样保持 1 ——
# 公网机器的暴露面已由 dmesg_restrict=1 + perf_event_paranoid=2 覆盖。
#
# ── 分层（对应 CHANGES-TODO T7）────────────────────────────────────────────
#   - 无条件层（5 项）：这 5 个键当前**已经等于有效默认值**，写出来不是收紧，
#     而是把意图写进仓库，让默认值漂移能在 diff 里被看见。来源分两类，别混：
#       * 内核默认：fs.protected_symlinks / protected_hardlinks / yama.ptrace_scope
#       * systemd 默认：fs.protected_fifos / protected_regular（内核初值是 0，
#         NixOS 的 /etc/sysctl.d/50-default.conf 由 systemd 置 1）
#     删掉这 5 行行为不变；保留的理由是 60-nixos.conf 每代都覆盖
#     50-default.conf，将来上游改默认值时这里能先看到差异。
#   - 受开关层（4 项）：真正会改变行为的项，由 modules.os.kernelHardening.enable 控制。
#
# ── AppArmor：不做，理由（不是漏配）────────────────────────────────────────
# 1. AppArmor 靠「每个程序一份 profile」工作。NixOS 的 security.apparmor.enable
#    只把 apparmor 加进 LSM 链并装用户态工具，**不自带通用 profile**；没写
#    security.apparmor.policies 时所有进程仍是 unconfined，收益≈ 0。
# 2. 代价是真实的：改 boot 的 lsm= 列表（要重启才生效）、每个新装程序都有踩
#    profile 的风险、出问题时排查成本高。
# 3. 本 fleet 的实际威胁模型（多用户 / 容器逃逸原语）已由
#    unprivileged_bpf_disabled=2、yama.ptrace_scope=1、
#    vm.unprivileged_userfaultfd=0 与模块黑名单覆盖。
# revisit: 开始跑不受信的多租户容器，或 nixpkgs 给出可直接复用的 profile 集合。
# 复核方式：`cat /sys/kernel/security/lsm`（不同内核变体可能不同，如 CachyOS）。
{
  config,
  lib,
  ...
}:
let
  cfg = config.modules.os.kernelHardening;
in
{
  options.modules.os.kernelHardening = {
    # 默认开启：这一层的项都是「收紧」而不是「放松」，且不涉及可用性权衡
    # （不做 /run noexec、不关 user namespace、不开 AppArmor）。
    enable = (lib.mkEnableOption "kernel hardening beyond the fleet default") // {
      default = true;
    };
  };

  config = lib.mkMerge [
    # ── 无条件层（5 项：当前均等于有效默认值，见文件头）─────────────────
    {
      boot.kernel.sysctl = lib.mkForce {
        # 符号链接 / 硬链接保护（内核默认 1）。
        "fs.protected_symlinks" = 1;
        "fs.protected_hardlinks" = 1;
        # FIFO / 普通文件保护。内核初值是 0；NixOS 上为 1 是 systemd 的
        # /etc/sysctl.d/50-default.conf 给的 —— 不是内核默认。
        # 不用 2：2 会额外覆盖 group-writable 且带 sticky 的目录，
        # 桌面共享目录 / 容器挂载点上会误伤正常写入。
        "fs.protected_fifos" = 1;
        "fs.protected_regular" = 1;

        # Yama LSM：只允许追踪自己的子进程。
        # 调试别的进程需要 CAP_SYS_PTRACE，或用 PR_SET_PTRACER 显式放行。
        "kernel.yama.ptrace_scope" = 1;
      };
    }

    # ── 受开关层（4 项）──────────────────────────────────────────────────
    (lib.mkIf cfg.enable {
      boot.kernel.sysctl = lib.mkForce {
        # 关掉非特权 BPF。2 = 需要重启/重新挂载才能由管理员打开，
        # 比 1（一次性关闭）更难被本地提权顺手打开。
        # Nix 构建与 rootless 容器走 user namespace，不受影响。
        "kernel.unprivileged_bpf_disabled" = 2;

        # BPF JIT 只对非特权程序做常量盲化，不给特权观测负载加开销。
        "net.core.bpf_jit_harden" = 1;

        # 禁用非特权 userfaultfd（容器逃逸与内核漏洞利用的常用原语）。
        "vm.unprivileged_userfaultfd" = 0;
      };

      # 缩小攻击面。只列本 fleet 确定不用的冷门协议与文件系统；
      # 不照抄 etc-nixos 的 24 项，避免以后想用 f2fs/exfat 时先得回来改黑名单。
      boot.blacklistedKernelModules = [
        # 冷门业余无线电 / 老式网络协议栈
        "ax25"
        "netrom"
        "rose"
        # 冷门只读文件系统（本 fleet 用 btrfs / ext4 / vfat / exfat）
        "adfs"
        "affs"
        "befs"
        "bfs"
        "efs"
        "freevxfs"
        "hfs"
        "hpfs"
        "jfs"
        "minix"
        "nilfs2"
        "omfs"
        "qnx4"
        "qnx6"
        "sysv"
        "ufs"
      ];
    })
  ];
}
