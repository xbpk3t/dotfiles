# 系统级加固（CHANGES-TODO T6 的优先 4 项）。
#
# 同目录有两个 hardening 模块，边界是「动内核参数」还是「动系统服务」：
#   kernel-hardening.nix 只管 boot.kernel.sysctl 与模块黑名单；
#   本文件动的是 systemd / nix-daemon / nix-ld / AppImage，属于「系统服务与
#   运行时兼容层」。混在一起会让两边的 diff 互相干扰。
#
# 分层：全部由 modules.os.hardening.enable 控制，默认 false。
# 由 desktop 类型层打开；VPS 按机器需要单独开（enableStrictShellChecks 在
# 小内存机器上会让一次 rebuild 变慢，见下）。
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.modules.os.hardening;
in
{
  options.modules.os.hardening = {
    enable = lib.mkEnableOption "system-level hardening (speechd / nix-daemon OOM / strict shell checks / nix-ld)";

    strictShellChecks = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        Whether to enable systemd.enableStrictShellChecks.

        ⚠ 这不是「一次性把问题暴露出来」：任何 shellcheck warning 都会让
        `nixos-rebuild` 直接失败，包括 nixpkgs 自己某些 unit 的历史遗留。
        所以先单机打开、修完再铺开，默认 false。
      '';
    };

    nixLd = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = ''
          Whether to enable programs.nix-ld with the fleet's default library set.
          Needed by prebuilt binaries (official Node builds, VS Code server,
          most vendor installers) on NixOS.
        '';
      };

      extraLibraries = lib.mkOption {
        type = lib.types.listOf lib.types.package;
        default = [ ];
        description = "Additional libraries to expose through nix-ld.";
      };
    };

    appimage = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Whether to register the AppImage binfmt handler.

        nixpkgs 已有 `programs.appimage.binfmt`，不要自己写 binfmt interpreter。
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    # ── 1. speechd ────────────────────────────────────────────────────────
    # speech-dispatcher 默认随 GNOME 拉进来，常驻约 700MiB（含依赖与语音数据）。
    # 本 fleet 不用屏幕阅读器；需要时在节点上单独打开。
    # 必须用 mkForce：GNOME 模块（nixos/modules/services/desktop-managers/gnome.nix）
    # 硬开 services.orca.enable = true，而 orca.nix 里是普通赋值
    # `services.speechd.enable = true;` —— 同优先级，普通赋值会直接冲突报错。
    # 注意这只关 speechd，不关 orca 本身；orca 需要 speechd 时在节点上覆盖回来。
    services.speechd.enable = lib.mkForce false;

    # ── 2. nix-daemon OOM 保护 ────────────────────────────────────────────
    # 让 OOM killer 优先挑别的进程，而不是正在做 GC/构建的 nix-daemon。
    # systemd 的 OOMScoreAdjust 是「越大越容易被杀」：正值（0~1000）提高
    # 被杀概率，负值（-1000~0）降低。这里必须用负值；-350 与原来的 350
    # 档位对应，但方向相反。
    systemd.services.nix-daemon.serviceConfig.OOMScoreAdjust = lib.mkDefault (-350);

    # ── 3. systemd shell 严格检查 ─────────────────────────────────────────
    systemd.enableStrictShellChecks = lib.mkDefault cfg.strictShellChecks;

    # ── 4. nix-ld + AppImage binfmt ───────────────────────────────────────
    programs.nix-ld = lib.mkIf cfg.nixLd.enable {
      enable = true;
      libraries =
        (with pkgs; [
          stdenv.cc.cc.lib
          libgcc
          glibc
          zlib
          openssl
          # 常见预编译二进制的运行时依赖
          curl
          libxml2
          libxcrypt
        ])
        ++ cfg.nixLd.extraLibraries;
    };

    # nixpkgs 自带的 binfmt 注册；不要手写 interpreter 路径。
    programs.appimage = lib.mkIf cfg.appimage {
      enable = true;
      binfmt = true;
    };
  };
}
