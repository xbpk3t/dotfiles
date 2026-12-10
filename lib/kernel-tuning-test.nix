# nix-unit suite：kernel-tuning 的内存/swap 与网络参数派生策略。
# 被测：lib/kernel-tuning.nix（与源码同目录）。
#
# 断言“内存规模 + swap 后端 -> 参数”的对应关系，防止跨主机回归：
#   - zram + 小内存要更积极换出（swappiness=100）
#   - 大内存 zram 保留默认倾向（60）
#   - zram 压缩算法按内存 + CPU 余量选择（≤8G 且 >2 核 zstd，否则 lz4）
#   - 无 zram 时按 SSD/HDD 回退
#   - oom_kill_allocating_task / overcommit_memory 是显式策略，不按内存推导
#   - 网络 buffer/BDP/conntrack 的阈值、分档与钳制
{ kernelTuning }:
let
  base = {
    bwMbps = 1000;
    rttMs = 30;
    cpuCores = 4;
  };
  sysctl = extra: kernelTuning.mkSysctl (base // extra);
  # 网络侧默认 4GiB / perf；用 extra 覆盖 bwMbps、rttMs、mode。
  net = extra: sysctl ({ memGiB = 4; } // extra);
in
{
  testMemorySwappinessZramSmall = {
    expr =
      (sysctl {
        memGiB = 4;
        zramEnabled = true;
      })."vm.swappiness";
    expected = 100;
  };

  testMemorySwappinessZramLarge = {
    expr =
      (sysctl {
        memGiB = 16;
        zramEnabled = true;
      })."vm.swappiness";
    expected = 60;
  };

  testMemorySwappinessDiskSsd = {
    expr =
      (sysctl {
        memGiB = 4;
        zramEnabled = false;
        isSsd = true;
      })."vm.swappiness";
    expected = 60;
  };

  testMemorySwappinessDiskHdd = {
    expr =
      (sysctl {
        memGiB = 4;
        zramEnabled = false;
        isSsd = false;
      })."vm.swappiness";
    expected = 20;
  };

  testMemoryOomKillAllocatingTaskDefault = {
    expr = (kernelTuning.mkMemoryPolicy { })."vm.oom_kill_allocating_task";
    expected = 0;
  };

  testMemoryOomKillAllocatingTaskOptIn = {
    expr =
      (kernelTuning.mkMemoryPolicy {
        oomKillAllocatingTask = true;
      })."vm.oom_kill_allocating_task";
    expected = 1;
  };

  testMemoryOvercommitDefault = {
    expr = (kernelTuning.mkMemoryPolicy { })."vm.overcommit_memory";
    expected = 1;
  };

  testMemoryOvercommitOverride = {
    expr =
      (kernelTuning.mkMemoryPolicy {
        overcommitMemory = 0;
      })."vm.overcommit_memory";
    expected = 0;
  };

  testMemoryZramProfileSmall = {
    expr = kernelTuning.mkZramProfile {
      memGiB = 4;
      cpuCores = 4;
    };
    expected = {
      algorithm = "zstd";
      priority = 5;
      memoryPercent = 50;
      memoryMax = 4 * 1024 * 1024 * 1024;
    };
  };

  testMemoryZramProfileTiny = {
    expr = kernelTuning.mkZramProfile {
      memGiB = 1;
      cpuCores = 1;
    };
    expected = {
      algorithm = "lz4";
      priority = 5;
      memoryPercent = 25;
      memoryMax = 4 * 1024 * 1024 * 1024;
    };
  };

  # 内存小但有 CPU 余量时仍用 zstd。
  testMemoryZramProfileTinyMultiCore = {
    expr = kernelTuning.mkZramProfile {
      memGiB = 1;
      cpuCores = 4;
    };
    expected = {
      algorithm = "zstd";
      priority = 5;
      memoryPercent = 25;
      memoryMax = 4 * 1024 * 1024 * 1024;
    };
  };

  testMemoryZramProfileLarge = {
    expr = kernelTuning.mkZramProfile {
      memGiB = 16;
      cpuCores = 16;
    };
    expected = {
      algorithm = "lz4";
      priority = 5;
      memoryPercent = 25;
      memoryMax = 4 * 1024 * 1024 * 1024;
    };
  };

  testMemoryZramProfileUnknown = {
    expr = kernelTuning.mkZramProfile { };
    expected = {
      algorithm = "lz4";
      priority = 5;
      memoryPercent = 25;
      memoryMax = 4 * 1024 * 1024 * 1024;
    };
  };

  # 算法边界：8G 仍走 zstd，9G 切到 lz4。
  testMemoryZramProfileAlgorithmBoundary = {
    expr = {
      at8 =
        (kernelTuning.mkZramProfile {
          memGiB = 8;
          cpuCores = 4;
        }).algorithm;
      at9 =
        (kernelTuning.mkZramProfile {
          memGiB = 9;
          cpuCores = 4;
        }).algorithm;
    };
    expected = {
      at8 = "zstd";
      at9 = "lz4";
    };
  };

  # CPU 余量边界：<=2 核留 lz4，>2 核才用 zstd。
  testMemoryZramProfileCoreGuard = {
    expr = {
      single =
        (kernelTuning.mkZramProfile {
          memGiB = 4;
          cpuCores = 1;
        }).algorithm;
      dual =
        (kernelTuning.mkZramProfile {
          memGiB = 4;
          cpuCores = 2;
        }).algorithm;
      quad =
        (kernelTuning.mkZramProfile {
          memGiB = 4;
          cpuCores = 4;
        }).algorithm;
    };
    expected = {
      single = "lz4";
      dual = "lz4";
      quad = "zstd";
    };
  };

  # 1G 链路：BDP 小于分档下限，buffer 由 16MiB 下限决定。
  testNetworkBuffer1G = {
    expr =
      let
        s = net {
          bwMbps = 1000;
          rttMs = 30;
        };
      in
      {
        rmemMax = s."net.core.rmem_max";
        tcpRmem = s."net.ipv4.tcp_rmem";
      };
    expected = {
      rmemMax = 16777216;
      tcpRmem = "4096 131072 16777216";
    };
  };

  # 10G 链路：BDP 超过 32MiB 下限，buffer 由 BDP 决定。
  testNetworkBuffer10G = {
    expr =
      let
        s = net {
          bwMbps = 10000;
          rttMs = 30;
        };
      in
      {
        rmemMax = s."net.core.rmem_max";
        tcpRmem = s."net.ipv4.tcp_rmem";
      };
    expected = {
      rmemMax = 112500736;
      tcpRmem = "4096 262144 112500736";
    };
  };

  # bal 档：BDP 乘 2，backlog 乘 2。
  testNetworkModeBal10G = {
    expr =
      let
        s = net {
          bwMbps = 10000;
          rttMs = 30;
          mode = "bal";
        };
      in
      {
        rmemMax = s."net.core.rmem_max";
        backlog = s."net.core.netdev_max_backlog";
      };
    expected = {
      rmemMax = 75001856;
      backlog = 500000;
    };
  };

  # aggr 档：BDP 乘 4，backlog 乘 4。
  testNetworkModeAggr10G = {
    expr =
      let
        s = net {
          bwMbps = 10000;
          rttMs = 30;
          mode = "aggr";
        };
      in
      {
        rmemMax = s."net.core.rmem_max";
        backlog = s."net.core.netdev_max_backlog";
      };
    expected = {
      rmemMax = 150003712;
      backlog = 1000000;
    };
  };

  # 小内存 + 高 BDP：buffer 被 memGiB 8%（perf capPct）封顶。
  testNetworkBdpCap = {
    expr =
      (net {
        bwMbps = 10000;
        rttMs = 200;
      })."net.core.rmem_max";
    expected = 343597383;
  };

  # conntrack 按内存线性增长，并受 floor/cap 钳制。
  testNetworkConntrackClamp = {
    expr = {
      floor = (net { memGiB = 4; })."net.netfilter.nf_conntrack_max";
      scale = (net { memGiB = 64; })."net.netfilter.nf_conntrack_max";
      cap = (net { memGiB = 256; })."net.netfilter.nf_conntrack_max";
    };
    expected = {
      floor = 262144;
      scale = 1048576;
      cap = 4194304;
    };
  };

  # steady 档固定 65536，且 established 超时缩到 1 天。
  testNetworkSteadyConntrack = {
    expr =
      let
        s = net { mode = "steady"; };
      in
      {
        max = s."net.netfilter.nf_conntrack_max";
        timeout = s."net.netfilter.nf_conntrack_tcp_timeout_established";
      };
    expected = {
      max = 65536;
      timeout = 86400;
    };
  };

  # <1G 链路：buffer 由 4MiB 分档下限与 BDP 共同决定。
  testNetworkBufferLowBandwidth = {
    expr =
      let
        s = net {
          bwMbps = 500;
          rttMs = 30;
        };
      in
      {
        rmemMax = s."net.core.rmem_max";
        tcpRmem = s."net.ipv4.tcp_rmem";
      };
    expected = {
      rmemMax = 5627904;
      tcpRmem = "4096 131072 5627904";
    };
  };

  # CPU 核数驱动 somaxconn/backlog，32 核是 NUMA 开关边界。
  testNetworkCpuScaling = {
    expr =
      let
        s4 = sysctl {
          memGiB = 4;
          cpuCores = 4;
        };
        s32 = sysctl {
          memGiB = 4;
          cpuCores = 32;
        };
      in
      {
        numa4 = s4."kernel.numa_balancing";
        numa32 = s32."kernel.numa_balancing";
        somaxconn4 = s4."net.core.somaxconn";
        somaxconn32 = s32."net.core.somaxconn";
        synBacklog4 = s4."net.ipv4.tcp_max_syn_backlog";
        synBacklog32 = s32."net.ipv4.tcp_max_syn_backlog";
      };
    expected = {
      numa4 = 0;
      numa32 = 1;
      somaxconn4 = 4096;
      somaxconn32 = 16384;
      synBacklog4 = 8192;
      synBacklog32 = 32768;
    };
  };

  # 拼错 mode 必须显式报错，而不是静默退化成某个档位。
  testNetworkUnknownModeRejected = {
    expr = (builtins.tryEval (net { mode = "typo"; })."net.core.netdev_max_backlog").success;
    expected = false;
  };
}
