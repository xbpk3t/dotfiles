# Rex（Superlogical 的终端复用器）—— Linux 侧只有 server，Mac 侧是完整 app。
#
# ── 边界：Linux 上没有客户端 ────────────────────────────────────────────────
# 官方口径（2026-12）："Native apps for Mac, iPhone and iPad, and Windows.
# Linux and Android are on the way." 所以 Linux 上装到的是 `rex` CLI + server：
# 能用 CLI 开 session / 发命令 / 读屏幕，但没有窗口、tab、pane 的可视界面。
# 实际用法是 Mac 上的 rex-app 通过 SSH/Tailscale 连到这里的 server。
#
# ── 为什么用 home-manager 模块而不是 NixOS 模块 ─────────────────────────────
# 官方两条路：
#   rex.nixosModules.default      → 系统级 shared server（rex 账号）或 login server，
#                                   多人/多账号共用一台机器时用；
#   rex.homeManagerModules.default → 以你自己的身份跑 personal server（user service）。
# 本仓是单人 fleet，personal server 更顺：家目录、ssh key、agent 状态都在自己账号下，
# 不需要额外的 rex 组与共享 socket。
#
# ⚠ personal server 是 **systemd user service**：登录时起、登出时停。要让它
# 在无人登录时也在，必须开 linger（hosts/_base/nixos-desktop/default.nix 里
# users.users.<user>.linger = true）。否则你从 Mac 连过来时 server 早就退了。
#
# ── macOS ─────────────────────────────────────────────────────────────────
# app 自带 server，`services.rex` 在 darwin 上会直接报错。所以 mba 只开
# programs.rex（写配置），并把 installCli 关掉（package = null）：二进制由
# rex-app cask 提供，避免两套 rex 抢同一个 socket。
{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.modules.devops.rex;
in
{
  imports = [ inputs.rex.homeManagerModules.default ];

  options.modules.devops.rex = {
    enable = lib.mkEnableOption "rex (terminal multiplexer; Linux 只有 server)";

    server = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        是否在本机跑 personal rex server。Linux 默认开；darwin 必须 false
        （app 自带 server，services.rex 在 darwin 上会让构建失败）。
      '';
    };

    installCli = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        是否由 nix 安装 rex 二进制（同时带 terminfo 与 ssh guard）。
        用 rex-app 的机器设 false：官方建议 package = null，否则两套 rex
        会抢同一个 socket。此时 terminfo/sshGuard 默认关闭，需要时跑一次
        `rex terminfo setup`。
      '';
    };

    configFile = lib.mkOption {
      type = lib.types.path;
      default = ./init.lua;
      description = ''
        programs.rex.config 的来源，内容会被写到 ~/.config/rex/init.lua。

        ⚠ 这是 path，求值时会被拷进 store：部署后 ~/.config/rex/init.lua 指向
        store 里的只读快照。改仓库文件后需要重新 `home-manager switch` 才生效，
        `rex config reload` 读到的是旧快照。若要「改完 reload 即生效」，改成
        mkOutOfStoreSymlink 指回工作树（受上游 option 类型限制时，至少不要
        期待 reload 生效）。
      '';
    };
  };

  # NOTE: [2026-12-08] 应rename为 rex-server (跟 herdr-server 对应)。另外现在 llm-agents 还没相应 nixpkgs，所以暂无必要优化这部分nix配置（并且还没决定要用 rex 作为我的ADE）。另，configFile 这个配置没必要做开关。如要用rex，到时再去gh上参考下别人的配置。
  config = lib.mkIf cfg.enable {
    programs.rex = {
      enable = true;
      config = cfg.configFile;
    }
    // lib.optionalAttrs (!cfg.installCli) { package = null; };

    # 只有 Linux 有 personal server；darwin 上保持 false。
    services.rex.enable = cfg.server && pkgs.stdenv.hostPlatform.isLinux;

    # server 与 installCli 组合校验：installCli=false 时 programs.rex.package=null，
    # 但 services.rex 会回退到 flake 自带包，导致 app 自带的 rex 与 service
    # 跑的 rex 是两个版本、抢同一个 socket。要 server 就必须由 nix 装 CLI。
    assertions = [
      {
        assertion = !(cfg.server && !cfg.installCli && pkgs.stdenv.hostPlatform.isLinux);
        message = "modules.devops.rex: Linux 上 server=true 时 installCli 也必须为 true（否则 service 会跑 flake 自带 rex，与 app 二进制抢 socket）";
      }
    ];
  };
}
