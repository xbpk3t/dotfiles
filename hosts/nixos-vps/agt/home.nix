{
  config,
  hostMeta,
  mylib,
  pkgs,
  ...
}:
let
  tailnetIp = hostMeta.tailscale.ip;

  # 备份 agt 上的项目、未提交 WIP 和 agent 状态到 R2（restic 仓库 rclone:r2:agt-backup）。
  # writeShellApplication：build 时跑 shellcheck（set -euo pipefail 也由它注入）。
  backupScript = pkgs.writeShellApplication {
    name = "restic-backup-agt";
    text = ''
      export PATH=${config.home.profileDirectory}/bin:/run/current-system/sw/bin:/usr/bin:/bin
      exec ${pkgs.restic}/bin/restic -r rclone:r2:agt-backup backup \
        ${config.home.homeDirectory}/Desktop \
        ${config.home.homeDirectory}/.claude \
        ${config.home.homeDirectory}/.codex \
        ${config.home.homeDirectory}/.config/opencode \
        --password-file ${config.sops.secrets.RESTIC_PASSWORD.path} \
        --exclude .git --exclude node_modules \
        --exclude dist --exclude public --exclude .DS_Store --tag agt
    '';
  };
in
{
  imports = [
    ../../_base/nixos-vps/home.nix
  ]
  ++ map mylib.relativeToRoot [
    "home/base"
    "home/nixos"
  ];

  modules = {
    infra = {
      basePackages.enable = true;
      android.enable = false;
    };

    devops = {
      basePackages.enable = true;
      cicd.enable = true;
      distrobox.enable = true;
      yazi.enable = true;
      fetch = {
        enable = true;
        driver = "microfetch";
      };

      helix.enable = true;

      tuicr.enable = true;

      herdr-core = {
        enable = true;
        # 4G 机器：不在重启后自动恢复屏幕/重任务，避免再次进入内存压力循环。
        settings.restore_screen = false;
      };

      cf.enable = true;
      rclone.enable = true;
      tf = {
        enable = true;
        opentofu.enable = true;
        terramate.enable = true;
        lint.enable = true;
        ansible.enable = true;
      };
      ssh = {
        enable = true;
        github.enable = true;
      };
    };

    AI = {
      apm.enable = true;
      ocr.enable = true;

      # Dim alpha：nix 管二进制 + model.json（复用同一份 globals gateway）。
      # 权限 commandRules / 全量 MCP / hooks / schedule 在 SQLite 里，理由见
      # home/base/AI/dimcode.nix 底部注释。
      dimcode.enable = true;

      # agt 是无人值守 agent 机：开 bypassPermissions，不再逐条确认。
      # 风险边界：sudo 仍需密码（无法提权），restic 每日备份 Desktop + agent state。
      claude = {
        enable = true;
        permissionMode = "yolo";
      };
      skills.enable = true;

      # 4G agent：把三个本地 stdio MCP 换成 hosted HTTP，保留工具但省掉
      # ~214M/会话的本地进程。默认仍是 stdio，其他 host 不受影响。
      mcp.httpServers = [
        "github"
        "context7"
        "tavily"
      ];
      dagu = {
        enable = true;
        # 只跑 scheduler；web UI 已关闭。
        web.enable = false;
        # 避开 VPS 上 Bifrost（LLM 网关）的 8090 和给 qbittorrent 预留的 8080。
        host = tailnetIp;
        port = 8081;
        schedulerPort = 8091;
        # 4G 机器：DAG 步骤是 scheduler 的子进程，同样受这个 service cgroup
        # 限制；scheduler 自身稳态约 127M，但 claude -p / wiki:digest 等步骤
        # 可达数百 MB。上限按步骤峰值给，而不是只按 scheduler 稳态。
        memoryHigh = "1000M";
        memoryMax = "1500M";
      };

      dsh.enable = false;

      # opencli-browser（Xvfb/chromium-agent/x11vnc）已按 B 方案移除：
      # 4G 内存跑不动 browser + 并行 digest，浏览器相关 DAG 迁到 macos-ws-mba。
      # 模块文件保留在 git 历史/未来 headless 需求时再恢复。

      # opencode CLI 保留；web UI 已关闭。bind/port 保留，方便以后恢复。
      opencode = {
        enable = false;
        web = {
          enable = false;
          bindAddress = tailnetIp;
          port = 4096;
        };
      };

    };

    xdg.enable = true;

    os = {
      basePackages.enable = true;
      disk.enable = true;
      BPF.enable = true;
      gpg.enable = true;
      network.enable = true;
      ssh.enable = true;
    };

    langs = {
      basePackages.enable = true;
      golang = {
        enable = true;
        gotools.enable = true;
      };
      python.enable = true;
      # NOTE(size-gate): rust 工具链当前 deny（独占 ~1.5 GiB，见
      # .taskfile/nix/size-budgets.yaml）。要写 Rust 用 `nix develop` 的 devShell。
      rust.enable = false;
      treefmt.enable = true;
      ts.enable = true;
      markdown.enable = true;
    };

    ms = {
      gateway = {
        enable = true;
        grpc.enable = true;
      };
      helm.enable = true;
    };

    langs.golang.scaffolding.enable = true;

    works = {
      crawler.enable = true;
      recon.enable = true;
      test.enable = true;
    };

    zzz.enable = true;
  };

  # herdr 会话组的内存硬上限（LUC-562）。
  #
  # herdr-core 用 `systemd-run --user --unit=hc-hold-<hash>` 起会话组，unit 名
  # 带哈希，没法按全名写 drop-in；systemd 支持「名字前缀」drop-in
  # （hc-hold-.service.d 覆盖所有同前缀单元），对 transient unit 实测生效。
  #
  # 只给 memory.max，不给 memory.high：high 是节流阀，page cache 也计入
  # memory.current，设低了会让整组在空闲时也恒定回收抖动（LUC-562 实测开机
  # 23 分钟 high 事件 1.7 万次、oom_kill 为 0，整机假死只能 reboot）。
  # 超 max 时内核在组内 OOM kill 最大的进程，也就是会话自己；herdr-core
  # 是另一个 cgroup，不受影响，能继续回收/重开会话。
  xdg.configFile."systemd/user/hc-hold-.service.d/memory.conf".text = ''
    # 由 hosts/nixos-vps/agt/home.nix 生成，请勿手改。
    [Service]
    MemoryMax=2400M
    MemorySwapMax=1G
  '';

  # Restic 备份：Desktop + agent state → R2。
  home.packages = [ pkgs.restic ];

  systemd.user.services.restic-backup = {
    Unit = {
      Description = "Restic backup of Desktop + agent state to R2";
      After = [ "sops-nix.service" ];
    };
    Service = {
      Type = "oneshot";
      ExecStart = "${backupScript}/bin/restic-backup-agt";
    };
  };

  systemd.user.timers.restic-backup = {
    Unit.Description = "Daily restic backup";
    Timer = {
      OnCalendar = "*-*-* 04:30:00";
      Persistent = true;
    };
    Install.WantedBy = [ "timers.target" ];
  };

  # NOTE(agt proxy 2026-11-16)：刻意不在这里全局注入 HTTP(S)_PROXY。
  # 历史：这坨是从 main 合并进来的 workaround；现在 mihomo TUN 已在系统层接管流量，
  # 且 mihomo-client 已把 Meta 加进 firewall.trustedInterfaces，解决了 TUN 回包被 DROP
  # 导致的 direct 超时。全局 proxy env 反而会和 fake-IP 打架（curl 的 NO_PROXY 认
  # 198.18.0.0/16，reqwest/atuin 不认），曾导致 atuin 5s connect timeout。
  # 结论：默认让 TUN 透明代理；个别工具确实需要 mixed-port 时，用该工具自己的
  # wrapper/alias 局部设置，不要污染整个 shell。容器/构建若需代理，也应在对应命令
  # 或 daemon 配置里显式传，而不是依赖 home.sessionVariables。
}
