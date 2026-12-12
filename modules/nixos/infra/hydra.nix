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

  # MagicDNS 设备名（默认等于节点名）。UI 走域名，见 publicUrl 的说明。
  devName = mylib.fleet.nodes."nixos-vps-dev".tailscale.hostname;

  # 参与自动部署（deploy.auto = true）的节点名。只有这些节点需要
  # per-host tested 分支；其余 NixOS 主机 Hydra 也会构建，但没有 comin
  # 消费它们的分支，推了就是垃圾分支。
  channelHosts = lib.concatStringsSep " " (
    lib.attrNames (lib.filterAttrs (_: node: (node.deploy or { }).auto or false) mylib.fleet.nodes)
  );

  # 与 nixpkgs hydra 模块内部的 hydraConf 是同一份内容（同 name 同内容 →
  # 同一个 store path）。三个服务直接读它，不经过 hydra-init preStart 写的
  # /var/lib/hydra/hydra.conf 符号链接——switch 时 systemd 的 unit 缓存可能
  # 让 preStart 晚一拍，服务会读到旧 conf（runcommand 静默消失）。
  hydraConf = pkgs.writeScript "hydra.conf" config.services.hydra.extraConfig;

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

  # Per-host channel hook：某台机器的 toplevel 构建成功后，把该 commit 推进到
  # `nixos-tested-<host>` 分支。comin 在各机上只跟自己的 tested 分支，因此：
  #   - 机器永远拿到「Hydra 已构建成功 + niks3 已缓存」的 revision（substitute
  #     命中是确定的，不再赌 Hydra 是否来得及在 comin poll 之前 build 完）；
  #   - 单机配置坏了只停滞自己的分支，其余机器照常更新；上游修复后无需人工
  #     干预即可自愈。
  #
  # 事件契约（Hydra::Plugin::RunCommand，按本仓锁定的 hydra 源码核对）：
  #   - `<runcommand>` 块写在 hydra.conf（extraConfig），由 hydra-notify 在
  #     buildFinished 时 fork 执行；
  #   - 命令拿到 $HYDRA_JSON（含 job / buildStatus / outputs），
  #     PATH 只有 $HYDRA_PLUGIN_PATH——所以 hook 必须是绝对路径的 store path，
  #     依赖全由 writeShellApplication 的 runtimeInputs 打进去；
  #   - job matcher `dots:dots-deploy:*` 只让本 jobset 的构建触发 hook。
  #
  # 触发语义：Hydra 对 drv 未变的 job 复用旧 build（发 cached_build_finished，
  # RunCommand 不支持），所以 tested 分支只在 closure 真正变化时推进。
  # 这正是唯一需要部署的场景：closure 没变的 commit 推分支也是 no-op。
  #
  # commit 反查：事件 JSON 不含 flake rev，只能回 PostgreSQL——
  # jobsetevalmembers(build→eval) join jobsetevals.flake，再从
  # `git+https://...?rev=<40hex>` 里截出 commit。flake jobset 的 eval 记录的
  # 是 immutable ref（带 rev），所以正常永远可解析；解析不到就报错退出，
  # 不会推错分支。
  #
  # 非阻塞：hook 慢（clone/fetch GitHub）会拖住 hydra-notify 的事件循环，
  # 所以真正的 push 用 setsid 后台执行，hook 本身只做过滤 + 触发，
  # 毫秒级返回。push 以 hydra-queue-runner（hydra-notify 的运行用户）身份
  # 跑，不需要 root / polkit / sudo。
  channelUpdate = pkgs.writeShellApplication {
    name = "hydra-channel-update";
    runtimeInputs = [
      pkgs.jq
      pkgs.util-linux
      pkgs.coreutils
    ];
    text = ''
      set -uo pipefail

      job="$(jq -r '.job' "$HYDRA_JSON")"
      status="$(jq -r '.buildStatus' "$HYDRA_JSON")"

      # Hydra 的 job 名按 ATerm 规则序列化：含 '.' 的段会带双引号
      # （实测 builds.job = "x86_64-linux.nixos-vps-dev"，引号是值的一部分）。
      # 去掉首尾引号再匹配。
      job="''${job%\"}"
      job="''${job#\"}"

      # 只关心 x86_64-linux.<host>（hydraJobs 的命名是 <system>.<host>）且
      # 构建成功的事件。其余（eval 失败、其他 job）直接退出。
      [ "$status" = 0 ] || exit 0
      case "$job" in
        x86_64-linux.*) ;;
        *) exit 0 ;;
      esac
      host="''${job#x86_64-linux.}"

      # 只推进参与自动部署的节点（其余主机没有 comin 跟它的分支）。
      channelHosts="${channelHosts}"
      case " $channelHosts " in
        *" $host "*) ;;
        *) exit 0 ;;
      esac

      buildId="$(jq -r '.build' "$HYDRA_JSON")"

      # 后台执行：hook 跑在 hydra-notify 的事件循环里，clone/fetch 若同步
      # 跑会阻塞通知分发。setsid 脱离会话后立即返回；flock 串行化并发 push。
      # 日志落盘，失败可在 /var/lib/hydra-channel/log/ 里查。
      logDir=/var/lib/hydra-channel/log
      mkdir -p "$logDir"
      setsid --fork ${pkgs.util-linux}/bin/flock /var/lib/hydra-channel/lock \
        ${lib.getExe channelPush} "$host" "$buildId" \
        >> "$logDir/$host.log" 2>&1 < /dev/null
    '';
  };

  # push 脚本：参数是 host 名，build id 只用于反查 commit。bare clone 首次
  # 懒建；幂等（rev 已在分支上就跳过）；只允许 FF 推进，出现分叉/回退直接
  # 报错——comin 拒绝 force-push 的分支，这里若绕过它会让三台机器的 tested
  # 分支进入不可复现状态。
  channelPush = pkgs.writeShellApplication {
    name = "hydra-channel-push";
    runtimeInputs = [
      pkgs.git
      pkgs.postgresql
      pkgs.coreutils
      pkgs.gnugrep
    ];
    text = ''
      set -euo pipefail

      host="$1"
      buildId="$2"
      branch="nixos-tested-$host"
      repoDir="/var/lib/hydra-channel/dots.git"

      # eval flake → commit。一个 build 可能挂在多个 eval 上（isNew=0 的
      # 重复 eval），任一条解析出 rev 即可。psql 以 pg 用户 hydra 走 peer
      # 认证（ident map: hydra hydra-queue-runner hydra）。
      rev="$(
        psql -X -A -t -h /run/postgresql -U hydra -d hydra -c \
          "select e.flake from jobsetevalmembers m
           join jobsetevals e on e.id = m.eval
           where m.build = $buildId and e.flake is not null
           order by e.id desc limit 10" \
        | grep -o 'rev=[0-9a-f]\{40\}' | head -1 | cut -d= -f2 || true
      )"
      if [ -z "$rev" ]; then
        echo "channel-push: cannot resolve flake rev for build $buildId" >&2
        exit 1
      fi

      if [ ! -d "$repoDir" ]; then
        git clone --bare https://github.com/xbpk3t/dots "$repoDir"
      fi
      cd "$repoDir"

      # 通配 refspec：tested 分支首次不存在时也不会让整个 fetch 失败。
      git -c credential.helper=${gitCredentialHelper} \
        fetch --quiet origin '+refs/heads/*:refs/remotes/origin/*' 2>/dev/null || true

      # rev 必须在 deploy 历史里：channel 只推进「过门禁」的 commit。
      if ! git merge-base --is-ancestor "$rev" refs/remotes/origin/deploy; then
        echo "channel-push: $rev is not on deploy; refusing to advance $branch" >&2
        exit 1
      fi

      if [ -f "refs/remotes/origin/$branch" ]; then
        # rev 已包含在分支里（分支在 rev 上或更前）：幂等跳过。
        if git merge-base --is-ancestor "$rev" "refs/remotes/origin/$branch"; then
          echo "channel-push: $branch already at or beyond $rev"
          exit 0
        fi
        # 分支落后且 rev 不是其后代 = 分叉，必须报错而不是覆盖。
        if ! git merge-base --is-ancestor "refs/remotes/origin/$branch" "$rev"; then
          echo "channel-push: $branch diverged from $rev; manual resolution needed" >&2
          exit 1
        fi
      fi

      git -c credential.helper=${gitCredentialHelper} \
        push --quiet origin "$rev:refs/heads/$branch"
      echo "channel-push: $branch -> $rev"
    '';
  };

  # git credential helper：token 从 sops 文件读，不出现在 git 命令行（ps 不可见）。
  # 文件 owner 是 hydra-queue-runner（hook/push 的运行用户）。
  gitCredentialHelper = pkgs.writeShellScript "git-credential-github-token" ''
    echo username=x
    echo "password=$(cat ${config.sops.secrets.GITHUB_CHANNEL_TOKEN.path})"
  '';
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
      # MagicDNS 名（设备名来自 fleet registry，后缀是 tailnet 域名）。
      # hydraURL 同时是 Referer 校验基准，必须与浏览器访问的地址一致：
      # 用域名登录后，再用 IP 访问只能看页面、登录会被拒。
      #
      # 与 substituter（niks3）不同，UI 不在部署/取包的关键路径上，多一条
      # DNS 依赖是可接受的；hydraURL 变了 hydra-init.restartTriggers 会
      # 自动重启相关 unit。
      default = "http://${devName}.tailf19540.ts.net:${toString cfg.port}";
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

        # RunCommand hook：job matcher 限定本 jobset；脚本只做过滤 + 触发
        # （见 channelUpdate 的注释）。extraConfig 会触发 hydra-init 的
        # restartTriggers，hydra-notify 也会跟着 reload（restartTriggers =
        # [ hydraConf ]）。
        extraConfig = ''
          <runcommand>
            job = dots:dots-deploy:*
            command = ${lib.getExe channelUpdate}
          </runcommand>
        '';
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

    # services / tmpfiles 合在一个 attrset 里，避免 statix repeated_keys。
    systemd = {
      services = {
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
        hydra-init = {
          restartTriggers = [
            config.services.hydra.hydraURL
            config.services.hydra.extraConfig
            config.services.hydra.notificationSender
          ];
          # 见 hydraConf 的注释：绕开符号链接，直接读 store 里的 conf。
          environment.HYDRA_CONFIG = lib.mkForce hydraConf;
        };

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

        # 见 hydraConf 的注释：绕开符号链接，直接读 store 里的 conf。
        hydra-server.environment.HYDRA_CONFIG = lib.mkForce hydraConf;
        hydra-notify.environment.HYDRA_CONFIG = lib.mkForce hydraConf;
      };

      # state 目录：裸仓 + flock 锁 + 日志。hook 与 push 都以
      # hydra-queue-runner（hydra-notify 的运行用户）身份跑，所以目录归它。
      tmpfiles.settings."10-hydra-channel"."/var/lib/hydra-channel" = {
        d = {
          user = "hydra-queue-runner";
          group = "hydra";
          mode = "0700";
        };
      };
    };

    # 只在 tailnet 暴露 UI；公网接口不开。
    networking.firewall.interfaces.tailscale0.allowedTCPPorts = [ cfg.port ];

    sops.secrets = {
      HYDRA_ADMIN_PASSWORD = {
        key = "hydra/admin_password";
        owner = "hydra";
        group = "hydra";
        mode = "0400";
      };
      # channel push 复用用户侧 gh token（API/github），不新增 key。
      # sops-nix 允许同一 key 以不同 owner 生成多个文件（同 niks3.nix 的
      # cf/r2/ak）：这里只给 hook/push 的运行用户 hydra-queue-runner，
      # hydra-server 等其他用户读不到。
      GITHUB_CHANNEL_TOKEN = {
        key = "API/github";
        owner = "hydra-queue-runner";
        group = "hydra";
        mode = "0400";
      };
    };
  };
}
