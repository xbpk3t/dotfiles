{
  config,
  lib,
  mylib,
  hostMeta,
  pkgs,
  stateVersion,
  userMeta,
  ...
}:
let
  cfg = config.modules.wsl;
in
{
  # WSL host 的公共系统基线。只取 os 目录里与物理机无关的部分：
  # - user-group：创建 luck + sops 密码
  # - i18n：locale/timezone
  # - journald：日志策略
  # - openssh：sshd（WSL 内 Tailscale 节点/远程登录用）
  # 不要整目录导入 modules/nixos/os：sysctl.nix 默认开 zram，
  # 并面向有 hardware 事实的物理机/VPS，core.nix 假设 bootloader。
  imports = map mylib.relativeToRoot [
    "modules/nixos/os/user-group.nix"
    "modules/nixos/os/i18n.nix"
    "modules/nixos/os/journald.nix"
    "modules/nixos/os/openssh.nix"
    "modules/nixos/infra/nix-tools.nix"
    "modules/nixos/infra/tailscale-client.nix"
  ];

  options.modules.wsl = {
    graphics.enable = lib.mkEnableOption "WSLg graphics (mesa/llvm) on this WSL host";

    maxJobs = lib.mkOption {
      type = lib.types.ints.positive;
      default = 2;
      description = "Nix max-jobs for this WSL host.";
    };

    cores = lib.mkOption {
      type = lib.types.ints.positive;
      default = 2;
      description = "Nix cores per job for this WSL host.";
    };
  };

  config = {
    # NixOS-WSL 负责 systemd、/etc/wsl.conf 和 Windows interop。
    wsl = {
      enable = true;
      defaultUser = userMeta.username;

      # /mnt/c 的文件按 uid 1001 呈现，和 luck 的固定 UID 对齐，
      # 避免 Windows 侧创建/移动过来的 repo 触发 git "dubious ownership"。
      # 注意：WSLg 的 /mnt/wslg/runtime-dir 仍由 WSL 以 uid 1000 创建；
      # CLI host 默认关 graphics，需要 WSLg 时再处理该目录属主或改用 uid 1000。
      wslConf.automount.options = lib.mkDefault "metadata,uid=1001,gid=100";
    };

    networking = {
      hostName = lib.mkDefault hostMeta.hostName;
      # WSL 网络由 Windows 管理；显式关闭 NixOS firewall，保留原行为。
      firewall.enable = false;
      # WSL 自己生成 /etc/resolv.conf；NixOS-WSL 的 generateResolvConf
      # 已经关闭 NixOS 侧 resolvconf，不需要 useHostResolvConf。
    };

    # NixOS-WSL 模块默认强制打开 hardware.graphics（WSLg）。
    # CLI host 默认关闭；需要 WSLg 的 host 设 modules.wsl.graphics.enable = true。
    hardware.graphics.enable = lib.mkForce cfg.graphics.enable;

    system.stateVersion = lib.mkDefault stateVersion;
    # WSL 生命周期由 Windows 管，不启用定时升级。
    system.autoUpgrade.enable = lib.mkForce false;

    # 固定 UID 1001（官方 release 的 nixos 用户占用 1000，且
    # users.mutableUsers=false 会在首次 switch 删除它）；automount 的 uid 已对齐。
    users.users.${userMeta.username}.uid = 1001;

    modules = {
      os = {
        journald.enable = true;
        openssh.enable = true;
      };
      infra.nix-tools = {
        enable = true;
        gc = {
          keepGenerations = 3;
          maxAge = "7d";
          dates = "daily";
        };
      };
      # 所有 WSL host 默认作为 tailnet client；不需要的 host 可显式关掉。
      networking.tailscale.enable = lib.mkDefault true;
    };

    # PA 只有 8GB RAM；构建时限制并发，避免 OOM。公司机器可按需覆盖。
    nix.settings = {
      max-jobs = lib.mkForce cfg.maxJobs;
      cores = lib.mkForce cfg.cores;
    };

    # ── WSLg：把 wayland socket 链进 XDG_RUNTIME_DIR ──────────────────────
    # NOTE: 只在 modules.wsl.graphics.enable = true 时生效。图形栈可以关，
    # 但链接服务必须跟着关，否则 CLI host 上白发一个永远不触发的 unit。
    environment.sessionVariables = lib.mkIf cfg.graphics.enable {
      # NOTE: Wayland 客户端未设时默认就是 wayland-0；显式写只是为了让
      # `echo $WAYLAND_DISPLAY` 可读、便于排查。
      WAYLAND_DISPLAY = "wayland-0";
    };

    # NOTE: WSLg 用 Windows 侧 uid 1000 创建 /mnt/wslg/runtime-dir，而本 host 的
    # luck 是 uid 1001（见上面「固定 UID 1001」）。符号链接只要求目标可读，
    # 不要求同属主，所以**不 chown**；但路径必须用 $XDG_RUNTIME_DIR，
    # 写死 /run/user/1000 会在 uid 1001 的机器上错位。
    systemd.user.services.wslg-wayland-link = lib.mkIf cfg.graphics.enable {
      description = "WSLg: link wayland socket into XDG_RUNTIME_DIR";

      # NOTE: oneshot + RemainAfterExit：建链是幂等的，重复触发也只是覆盖一次。
      # 没有 sleep 轮询，没有抢跑。
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = "${
          pkgs.writeShellApplication {
            name = "wslg-wayland-link";
            text = ''
              src=/mnt/wslg/runtime-dir
              dst=''${XDG_RUNTIME_DIR:-/run/user/${toString config.users.users.${userMeta.username}.uid}}
              mkdir -p "$dst"
              for f in wayland-0 wayland-0.lock; do
                if [ -e "$src/$f" ]; then
                  ln -sfn "$src/$f" "$dst/$f"
                  echo "linked $dst/$f -> $src/$f"
                fi
              done
            '';
          }
        }/bin/wslg-wayland-link";
      };
    };

    # NOTE: 用 path unit 代替 `while true + sleep 5`：
    #   - PathExists：启动时 socket 已存在 → 立即触发一次（覆盖开机先后顺序）；
    #   - PathChanged：WSLg 重启/重建 socket → 再触发一次；
    #   - 两者都是事件驱动，平时零开销。
    # 宿主没启用 WSLg（/mnt/wslg 不存在）时这个 path unit 永远不会触发 ——
    # 安静失败，不报错。
    systemd.user.paths.wslg-wayland-link = lib.mkIf cfg.graphics.enable {
      description = "Watch WSLg runtime-dir for wayland socket";
      wantedBy = [ "default.target" ];
      pathConfig = {
        PathExists = "/mnt/wslg/runtime-dir/wayland-0";
        PathChanged = "/mnt/wslg/runtime-dir/wayland-0";
        Unit = "wslg-wayland-link.service";
      };
    };
  };
}
