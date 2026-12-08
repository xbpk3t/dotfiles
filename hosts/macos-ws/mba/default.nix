{
  inputs,
  mylib,
  pkgs,
  userMeta,
  ...
}:
let
  inherit (userMeta) username;

  # launchd 的 ProgramArguments 要的是可执行文件路径；writeShellApplication 在
  # build 时跑 shellcheck（set -euo pipefail 也由它注入）。
  pruneScript = pkgs.writeShellApplication {
    name = "nix-prune-generations";
    text = ''
      /nix/var/nix/profiles/default/bin/nix-env -p /nix/var/nix/profiles/system --delete-generations +3 || true
      /nix/var/nix/profiles/default/bin/nix-collect-garbage --delete-older-than 7d
    '';
  };
in
{
  imports = [
    inputs.sops-nix.darwinModules.sops
    (mylib.relativeToRoot "secrets/default.nix")
    (mylib.relativeToRoot "modules/darwin")
  ];

  modules = {
    infra.nezha.agent = {
      enable = true;
      server = mylib.fleet.nezha.server;
      # Stable per-host identity; generated once with uuidgen.
      uuid = "aed69b58-0786-46e6-ba6d-8600d394a911";
    };

    networking.mihomo-client = {
      # Mihomo (Clash.Meta) proxy service (client)
      # wild 订阅源由 sops 自动发现（SUB_* secrets → sub.<name>），host 无需配置
      enable = true;
      # workstation focus policy：与 VPS 的 DIRECT 策略相反，这里主动阻断。
      extraRules = [
        "DOMAIN-SUFFIX,zhihu.com,REJECT"
        "DOMAIN-SUFFIX,bilibili.com,REJECT"
      ];
    };
  };

  modules.darwin = {
    brew.enable = true;
    power.enable = true;
    sec.enable = true;
    determinate.enable = true;
    environment.enable = true;
    ssh.enable = true;
    networking.enable = true;
    tailscale-client.enable = true;
  };

  # https://mynixos.com/nix-darwin/options/launchd
  # 之所以放在这里，因为不同host的launchd本就不同
  #
  # ——— [2026-08-18] 磁盘治理：根权限清理 ———
  # 用户态清理（go-build / docker prune / var/folders / mole cleanup）走 dagu（home/base/AI/dagu/mac.yml，每月）；
  # 这里只放需要 root 的系统内容（nix generations 裁剪）。
  launchd = {
    daemons = {

      # TODO: [2026-09-03] 等 Determinate-Nix 原生支持GC + prune system generations 之后，可以把这个launchd踢掉
      #
      # Determinate Nixd 的 automatic GC 负责 store 级回收，不会自动裁剪旧 system generations。
      # 这里在 Darwin host 层补一条最小化 retention policy：保留最近 3 代 + 7 天。
      # 由于 system daemon 本身以 root 运行，脚本即等价于手动
      # `sudo nix-env ... +3 && sudo nix-collect-garbage --delete-older-than 7d`。
      nix-prune-generations = {
        # 用 daemon 级 `command` 让 nix-darwin 自动包 /bin/wait4path /nix/store，
        # 避免 3:10 恰好开机、/nix 尚未挂载时 exec 失败且 launchd 不再重试。
        command = "${pruneScript}/bin/nix-prune-generations";
        serviceConfig = {
          Label = "local.nix.prune.generations";
          # 注意：nix-env / nix-collect-garbage 不在 /run/current-system/sw/bin/
          # （system profile），而在 /nix/var/nix/profiles/default/bin/
          # （nix-daemon default profile）。用 nix-profile 路径而非 store 路径，
          # 避免 GC 后二进制消失。
          StartCalendarInterval = [
            {
              Hour = 3;
              Minute = 10;
            }
          ];
          ThrottleInterval = 86400;
          Nice = 5;

          StandardOutPath = "/Users/${username}/Library/Logs/nix-prune-generations.log";
          StandardErrorPath = "/Users/${username}/Library/Logs/nix-prune-generations.log";
          EnvironmentVariables = {
            PATH = "/nix/var/nix/profiles/default/bin:/run/current-system/sw/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin";
          };
          WorkingDirectory = "/Users/${username}";
        };
      };
    };
  };
}
