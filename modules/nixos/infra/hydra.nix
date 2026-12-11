# Hydra build farm：单机 evaluator + queue-runner，产物经 post-build-hook 推送 niks3。
#
# Why 单机：
#   - 三台 VPS 的 toplevel 绝大多数依赖命中 cache.nixos.org，真正需要编译的只有
#     本仓自己的模块；dev（5 vCPU / 5.8 GiB）足够。
#   - 分布式 build farm 会引入 ssh 构建机、签名分发、并发调度一整套运维面，
#     收益与当前规模不成比例。
#
# 并发刻意压到 1：dev 只有 5.8 GiB，queue-runner 默认按核数并行，遇到
# nixpkgs 大件（python / rust / chromium 类）会 OOM。
#
# jobset 引导（为什么是一次性 API 而不是 declarative）：
#   Hydra 的 declarative project 仍然要在 UI/API 里配置一次 project 的
#   declfile/decltype/declvalue；它能省的只是「以后改 jobset」这一步。
#   而本仓用单个 flake jobset（`hydraJobs` 覆盖整个 fleet），新增 host 只改
#   flake、不需要动 jobset，declarative 的增量收益接近零，却要多维护一个
#   legacy `ci/jobsets.nix`。所以这里用幂等 oneshot 走 API 建 project+jobset：
#   跑一次即收敛，dev 重装后也能自愈。
{
  config,
  inputs,
  lib,
  mylib,
  pkgs,
  ...
}:
let
  cfg = config.modules.infra.hydra;
  devIp = mylib.fleet.nodes."nixos-vps-dev".tailscale.ip;

  # 单个 flake jobset：flake 的 `hydraJobs.<host>` 提供全部构建目标。
  # 跟 `deploy` 分支而不是 main：CI 在 flake-check 通过后才快进该分支，
  # 因此 Hydra 只构建「已通过门禁」的 commit。
  bootstrap = pkgs.writeShellApplication {
    name = "hydra-bootstrap";
    runtimeInputs = [
      pkgs.curl
      pkgs.jq
      pkgs.coreutils
    ];
    text = ''
      set -uo pipefail

      # bootstrap 从本机打 Hydra 自己的 API：固定走 loopback，不能用 listenHost
      # （默认 0.0.0.0，curl 到 0.0.0.0 不通）。
      base="http://127.0.0.1:${toString cfg.port}"
      user="${cfg.adminUser}"
      pass="$(cat "$CREDENTIALS_DIRECTORY/admin-password")"
      project="dots"
      jobset="dots-deploy"

      # 等待 hydra-server 起来；hydra-init 可能还在迁移 schema。
      for _ in $(seq 1 60); do
        if curl -fsS "$base/login" -o /dev/null 2>/dev/null; then
          break
        fi
        sleep 2
      done

      # 登录拿 session cookie；Hydra 的写接口都要 CSRF token + session。
      jar="$(mktemp)"
      trap 'rm -f "$jar"' EXIT
      curl -fsS -c "$jar" -b "$jar" \
        -d "username=$user" -d "password=$pass" \
        "$base/login" -o /dev/null

      csrf="$(curl -fsS -c "$jar" -b "$jar" "$base/project/$project" 2>/dev/null \
        | grep -o 'name="csrf_token" value="[^"]*"' | head -1 | sed 's/.*value="//;s/"$//')"
      if [ -z "$csrf" ]; then
        # 项目还不存在时页面 404，从任意页面取 CSRF。
        csrf="$(curl -fsS -c "$jar" -b "$jar" "$base/" \
          | grep -o 'name="csrf_token" value="[^"]*"' | head -1 | sed 's/.*value="//;s/"$//')"
      fi

      create_project() {
        curl -fsS -c "$jar" -b "$jar" \
          --data-urlencode "csrf_token=$csrf" \
          --data-urlencode "name=$project" \
          --data-urlencode "displayname=dots" \
          --data-urlencode "description=push main -> flake-check -> deploy branch -> Hydra -> niks3 -> comin" \
          --data-urlencode "enabled=1" \
          --data-urlencode "visible=1" \
          "$base/admin/projects/create" -o /dev/null
      }

      if ! curl -fsS -c "$jar" -b "$jar" "$base/project/$project" -o /dev/null 2>/dev/null; then
        echo "creating project $project"
        create_project || true
        # 项目页现在是 200，重新取 CSRF。
        csrf="$(curl -fsS -c "$jar" -b "$jar" "$base/project/$project" \
          | grep -o 'name="csrf_token" value="[^"]*"' | head -1 | sed 's/.*value="//;s/"$//')"
      fi

      if curl -fsS -c "$jar" -b "$jar" "$base/jobset/$project/$jobset" -o /dev/null 2>/dev/null; then
        echo "jobset $project/$jobset already exists"
        exit 0
      fi

      echo "creating jobset $project/$jobset"
      curl -fsS -c "$jar" -b "$jar" \
        --data-urlencode "csrf_token=$csrf" \
        --data-urlencode "name=$jobset" \
        --data-urlencode "description=deploy branch" \
        --data-urlencode "type=1" \
        --data-urlencode "flake=git+https://github.com/xbpk3t/dots?ref=deploy" \
        --data-urlencode "checkinterval=120" \
        --data-urlencode "schedulingshares=1" \
        --data-urlencode "enabled=1" \
        --data-urlencode "visible=1" \
        "$base/jobset/$project/create" -o /dev/null
    '';
  };
in
{
  imports = [ inputs.niks3.nixosModules.niks3-auto-upload ];

  options.modules.infra.hydra = {
    enable = lib.mkEnableOption "Hydra build farm";

    port = lib.mkOption {
      type = lib.types.port;
      default = 3000;
      description = "Hydra web UI / API port.";
    };

    listenHost = lib.mkOption {
      type = lib.types.str;
      default = "0.0.0.0";
      description = ''
        Address Hydra listens on. 0.0.0.0 + the `tailscale0` firewall rule
        (same shape as Nezha / sing-box on this host); nothing is opened on
        the public interface.
      '';
    };

    maxJobs = lib.mkOption {
      type = lib.types.ints.positive;
      default = 1;
      description = ''
        Maximum parallel builds. Keep at 1 on a 6 GiB host; some nixpkgs
        derivations alone exceed 2 GiB RSS.
      '';
    };

    minimumDiskFreeGiB = lib.mkOption {
      type = lib.types.ints.positive;
      default = 10;
      description = ''
        Stop scheduling builds below this much free disk. Hydra otherwise fills
        /nix and takes the host down with it.
      '';
    };

    adminUser = lib.mkOption {
      type = lib.types.str;
      default = "admin";
      description = "Hydra admin account created at activation.";
    };

    publicUrl = lib.mkOption {
      type = lib.types.str;
      default = "http://${devIp}:${toString cfg.port}";
      description = "URL used in Hydra's own links (emails, build pages).";
    };
  };

  config = lib.mkIf cfg.enable {
    services.hydra = {
      enable = true;
      hydraURL = cfg.publicUrl;
      notificationSender = "hydra@localhost";
      inherit (cfg) listenHost;
      inherit (cfg) port;
      minimumDiskFree = cfg.minimumDiskFreeGiB;
      minimumDiskFreeEvaluator = cfg.minimumDiskFreeGiB;
      # 允许从 cache 取依赖，否则每个 toplevel 都要从源码编译一遍。
      useSubstitutes = true;
      extraConfig = ''
        max_parallel_builds = ${toString cfg.maxJobs}
      '';
      queueRunner.settings.maxDbConnections = 16;
    };

    # Hydra 以 hydra 用户跑构建；它需要能读 niks3 的 token 才能推产物。
    # post-build-hook 由 niks3-auto-upload 模块注入到 nix.conf。
    services.niks3-auto-upload = {
      enable = true;
      serverUrl = "http://127.0.0.1:${toString config.modules.infra.niks3.port}";
      authTokenFile = config.sops.secrets.NIKS3_API_TOKEN.path;
    };

    # 一次性引导：建 project + flake jobset。幂等，已存在则直接退出。
    systemd.services.hydra-bootstrap = {
      description = "Create the Hydra project and flake jobset";
      wantedBy = [ "multi-user.target" ];
      after = [
        "hydra-init.service"
        "hydra-server.service"
      ];
      requires = [ "hydra-init.service" ];
      wants = [ "hydra-server.service" ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        LoadCredential = "admin-password:${config.sops.secrets.HYDRA_ADMIN_PASSWORD.path}";
        ExecStart = lib.getExe bootstrap;
      };
    };

    # admin 账号必须在 bootstrap 之前存在。
    systemd.services.hydra-admin = {
      description = "Create the Hydra admin user";
      wantedBy = [ "multi-user.target" ];
      after = [ "hydra-init.service" ];
      requires = [ "hydra-init.service" ];
      before = [ "hydra-bootstrap.service" ];
      path = [ config.services.hydra.package ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        User = "hydra";
        LoadCredential = "admin-password:${config.sops.secrets.HYDRA_ADMIN_PASSWORD.path}";
      };
      script = ''
        # 已存在时 hydra-create-user 会更新密码与角色，重复执行安全。
        hydra-create-user ${lib.escapeShellArg cfg.adminUser} \
          --full-name 'dots admin' \
          --email-address 'admin@localhost' \
          --password "$(cat "$CREDENTIALS_DIRECTORY/admin-password")" \
          --role admin
      '';
    };

    # 只在 tailnet 暴露 UI；公网接口不开。
    networking.firewall.interfaces.tailscale0.allowedTCPPorts = [ cfg.port ];

    sops.secrets.HYDRA_ADMIN_PASSWORD = {
      key = "hydra/admin_password";
      owner = "hydra";
      group = "hydra";
      mode = "0400";
    };
  };
}
