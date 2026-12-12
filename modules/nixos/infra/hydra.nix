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
  ports = import ../../../lib/infra-ports.nix;

  cfg = config.modules.infra.hydra;

  # 与 substituter 同一策略：tailnet IP 而不是域名，避免在关键路径上多一条
  # DNS 依赖（详见 lib/nix-cache-settings.nix 的说明）。IP 来自 fleet SSOT。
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

      # Hydra 的写接口是 REST：`PUT /project/<name>` 建 project，
      # `PUT /project/<name>/jobset/<name>` 建 jobset。旧版的
      # `POST /admin/projects/create` 在这版里不存在（会 500）。
      #
      # Hydra 还会校验写请求的 Referer 必须等于 hydraURL，所以这里用
      # publicUrl（= hydraURL）而不是 loopback 地址，并显式带上 Referer。
      base="${cfg.publicUrl}"
      user="${cfg.adminUser}"
      pass="$(cat "$CREDENTIALS_DIRECTORY/admin-password")"
      project="dots"
      jobset="dots-deploy"

      # 等待 hydra-server 起来；hydra-init 可能还在迁移 schema。
      for _ in $(seq 1 60); do
        if curl -fsS -H "Referer: $base/" "$base/" -o /dev/null 2>/dev/null; then
          break
        fi
        sleep 2
      done

      jar="$(mktemp)"
      trap 'rm -f "$jar"' EXIT

      curl -fsS -c "$jar" -b "$jar" -H "Referer: $base/" \
        -d "username=$user" --data-urlencode "password=$pass" \
        "$base/login" -o /dev/null

      project_exists() {
        curl -fsS -c "$jar" -b "$jar" -H "Referer: $base/" \
          -H 'Accept: application/json' "$base/project/$project" -o /dev/null 2>/dev/null
      }

      jobset_exists() {
        curl -fsS -c "$jar" -b "$jar" -H "Referer: $base/" \
          -H 'Accept: application/json' "$base/jobset/$project/$jobset" -o /dev/null 2>/dev/null
      }

      if project_exists; then
        echo "project $project already exists"
      else
        echo "creating project $project"
        curl -fsS -c "$jar" -b "$jar" -X PUT -H "Referer: $base/" \
          -H 'Accept: application/json' \
          --data-urlencode "name=$project" \
          --data-urlencode "displayname=dots" \
          --data-urlencode "description=main -> gate -> deploy -> Hydra -> niks3 -> comin" \
          --data-urlencode "enabled=1" \
          --data-urlencode "visible=1" \
          "$base/project/$project" -o /dev/null
      fi

      if jobset_exists; then
        echo "jobset $project/$jobset already exists"
        exit 0
      fi

      echo "creating jobset $project/$jobset"
      curl -fsS -c "$jar" -b "$jar" -X PUT -H "Referer: $base/" \
        -H 'Accept: application/json' \
        --data-urlencode "name=$jobset" \
        --data-urlencode "description=deploy branch" \
        --data-urlencode "type=1" \
        --data-urlencode "flake=git+https://github.com/xbpk3t/dots?ref=deploy" \
        --data-urlencode "checkinterval=120" \
        --data-urlencode "schedulingshares=1" \
        --data-urlencode "keepnr=5" \
        --data-urlencode "enabled=1" \
        --data-urlencode "visible=1" \
        "$base/jobset/$project/$jobset" -o /dev/null
    '';
  };
in
{
  imports = [ inputs.niks3.nixosModules.niks3-auto-upload ];

  options.modules.infra.hydra = {
    enable = lib.mkEnableOption "Hydra build farm";

    port = lib.mkOption {
      type = lib.types.port;
      default = ports.hydraPort;
      defaultText = lib.literalExpression "ports.hydraPort";
      description = ''
        Hydra web UI / API port. 与 tailnet ACL 的 grant、以及 users 侧书签
        共用 lib/infra-ports.nix 里的同一个常量。
      '';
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
        Maximum parallel builds on the local hydra-builder. Keep at 1 on a
        6 GiB host; some nixpkgs derivations alone exceed 2 GiB RSS.

        This is the *only* concurrency knob in this Hydra version — the old
        `max_parallel_builds` hydra.conf key is gone (the queue runner no
        longer reads it; concurrency lives in the builder now).
      '';
    };

    minimumDiskFreeGiB = lib.mkOption {
      type = lib.types.ints.positive;
      default = 10;
      description = ''
        Stop the queue runner and evaluator below this much free disk
        (`spacestopstart` timer, checked every 5 min). Hydra otherwise fills
        /nix and takes the host down with it.

        Note this guards the *scheduler*, not the builder: a build already in
        flight can still fill the disk. nix's own `min-free`/`max-free`
        (nix-tools.nix) is the second line of defence.
      '';
    };

    adminUser = lib.mkOption {
      type = lib.types.str;
      default = "admin";
      description = "Hydra admin account created at activation.";
    };

    publicUrl = lib.mkOption {
      type = lib.types.str;
      # tailnet IP（fleet registry 派生）。hydraURL 同时是 Referer 校验基准，
      # 必须与浏览器访问的地址一致，所以这里不做域名跳转。
      default = "http://${devIp}:${toString cfg.port}";
      description = "URL used in Hydra's own links (emails, build pages).";
    };
  };

  config = lib.mkIf cfg.enable {
    services = {
      hydra = {
        enable = true;
        hydraURL = cfg.publicUrl;
        notificationSender = "hydra@localhost";
        inherit (cfg) listenHost;
        inherit (cfg) port;
        minimumDiskFree = cfg.minimumDiskFreeGiB;
        minimumDiskFreeEvaluator = cfg.minimumDiskFreeGiB;
        # 允许从 cache 取依赖，否则每个 toplevel 都要从源码编译一遍。
        useSubstitutes = true;
        # 注意：`max_parallel_builds` 是旧版 Hydra 的 hydra.conf 键，这一版
        # （queue-runner 已 Rust 化）根本不读它——并发上限现在由 hydra-builder
        # 的 `maxJobs` 决定，见下面 services.hydra-builder。别再加回来。
        queueRunner.settings.maxDbConnections = 16;
      };

      # 这版 Hydra 把「执行构建」拆给了独立的 hydra-builder：queue-runner 只调度，
      # builder 通过 gRPC 注册并自己跑构建。不同时启动 builder 时，所有 build
      # 都会以 `unsupported system type` 失败（buildstep status 9）。
      #
      # 单机部署：builder 与 queue-runner 同机，走 localhost gRPC。
      hydra-builder = {
        enable = true;
        queueRunnerAddr = "http://[::1]:50051";
        settings = {
          inherit (cfg) maxJobs;
          speedFactor = 1;
          systems = [ "x86_64-linux" ];
        };
      };
    };

    # Hydra 以 hydra 用户跑构建；它需要能读 niks3 的 token 才能推产物。
    # post-build-hook 由 niks3-auto-upload 模块注入到 nix.conf。
    services.niks3-auto-upload = {
      enable = true;
      serverUrl = "http://127.0.0.1:${toString config.modules.infra.niks3.port}";
      authTokenFile = config.sops.secrets.NIKS3_API_TOKEN.path;
    };

    # 三个 unit 合在一个 attrset 里，避免 statix repeated_keys。
    systemd.services = {
      # 一次性引导：建 project + flake jobset。幂等，已存在则直接退出。
      hydra-bootstrap = {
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

      # hydra-init 的 preStart 才写 /var/lib/hydra/hydra.conf 这个符号链接
      # （nixpkgs 模块用 `ln -sf`）。hydra-init 是一次性 oneshot，改
      # hydraURL / extraConfig 后如果只 switch，符号链接仍指向旧 store 路径，
      # hydra-server 会继续用旧 base_uri —— 表现为「改了配置但 Referer 校验
      # 还是按老 URL 走」，很难查。所以配置变更时强制重跑一次。
      hydra-init.restartTriggers = [
        config.services.hydra.hydraURL
        config.services.hydra.extraConfig
        config.services.hydra.notificationSender
      ];

      # admin 账号必须在 bootstrap 之前存在。
      hydra-admin = {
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
