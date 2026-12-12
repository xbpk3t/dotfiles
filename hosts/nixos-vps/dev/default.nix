{
  config,
  pkgs,
  userMeta,
  ...
}:
let
  ports = import ../../../lib/infra-ports.nix;
in
{
  imports = [
    ../../_base/nixos-vps/default.nix
    ../../../secrets/default.nix
  ];

  modules = {
    networking.tailscale = {
      # dev 是唯一 exit node；DERP 只保留 agt（见 terranix.nix 的 derpMap）。
      exitNode = true;
    };

    infra = {
      singbox-server.enable = true;

      # build farm + binary cache（只有 dev 跑）。三台 VPS 的 toplevel 都从这里
      # substitute，因此不把 nixpkgs 大件重新编译一遍。
      niks3.enable = true;
      hydra.enable = true;

      # pull 模式部署：本机进程执行 switch，不在任何 SSH 会话里。
      # 开关不在这里：`deploy.auto`（meta.nix）是唯一声明点，
      # 模块的 enable 由它派生。
      comin = {
        # sshd/tailscaled 基线由模块固定加上，这里只声明本机增量。
        extraHealthUnits = [
          "docker.service"
          "sing-box.service"
          "nezha.service"
          "nezha-agent.service"
          "tailscale-serve.service"
        ];
      };

      healthchecks = {
        enable = true;
        urlFile = config.sops.secrets.HEALTHCHECKS_VPS_DEV.path;
        # If the dashboard is down while the host is up, ping /fail so
        # Healthchecks alerts instead of reporting a healthy host.
        healthUrl = "http://127.0.0.1:${toString config.modules.infra.nezha.hub.port}/";
      };
      # 稳定 UUID：`uuidgen` 生成一次后固定，避免 hostname/FQDN 变化导致重复注册。
      nezha.agent.uuid = "2fe2025b-cc20-4e43-b0dc-d9d24c31fbe4";
    };
  };

  # Nezha state backup: keep the SQLite DB and the dashboard config in a
  # dedicated restic repo under the existing R2 backup bucket. The restic
  # NixOS module provides the systemd timer, encryption, retention and the
  # `restic-nezha` wrapper; no custom timer.
  sops.templates = {
    "restic-nezha-repository".content = "s3:${config.sops.placeholder.CF_R2_ENDPOINT}/agt-backup/nezha";
    "restic-nezha-env".content = ''
      AWS_ACCESS_KEY_ID=${config.sops.placeholder.CF_R2_AK}
      AWS_SECRET_ACCESS_KEY=${config.sops.placeholder.CF_R2_SK}
      AWS_DEFAULT_REGION=auto
    '';
  };

  services.restic.backups.nezha = {
    repositoryFile = config.sops.templates."restic-nezha-repository".path;
    passwordFile = config.sops.secrets.RESTIC_PASSWORD.path;
    environmentFile = config.sops.templates."restic-nezha-env".path;

    # Do not copy a live SQLite file. `.backup` produces a consistent
    # snapshot inside the service's RuntimeDirectory; restic then backs up
    # that copy together with the generated dashboard config.
    backupPrepareCommand = ''
      ${pkgs.sqlite}/bin/sqlite3 /var/lib/nezha/sqlite.db ".backup '/run/restic-backups-nezha/sqlite.db'"
      if [ -f /etc/nezha/config.yaml ]; then
        ${pkgs.coreutils}/bin/cp /etc/nezha/config.yaml /run/restic-backups-nezha/config.yaml
      fi
    '';
    paths = [ "/run/restic-backups-nezha" ];
    backupCleanupCommand = ''
      ${pkgs.coreutils}/bin/rm -f /run/restic-backups-nezha/sqlite.db /run/restic-backups-nezha/config.yaml
    '';

    initialize = true;
    timerConfig = {
      OnCalendar = "hourly";
      Persistent = true;
      RandomizedDelaySec = "5m";
    };
    pruneOpts = [
      "--keep-hourly 24"
      "--keep-daily 7"
      "--keep-weekly 4"
      "--keep-monthly 3"
    ];
    checkOpts = [ "--read-data-subset=1%" ];
    extraBackupArgs = [ "--tag nezha" ];
  };

  # LUC-585：China client → agt Caddy → dev 的 kernel-TCP relay。
  # 用 host Caddy（不是 Docker 容器）避免容器启动时 tailnet IP 尚未就绪导致
  # `100.101.189.7:8082` bind 失败；`:8082` 全接口 + 防火墙只放行 tailscale0，
  # 再加 remote_ip 兜底。上游仍由 AxonHub 的 API key 鉴权。
  # 8080 保留给 qbittorrent（见 home.nix）；8081/8091 被 dagu 占用，8090 是 AxonHub。
  # 3430 是 Magpie WebUI：Docker 发布到 tailnet IP 时走 userland-proxy，流量进 INPUT，
  # 因此必须在 tailscale0 放行，否则从 tailnet 访问表现为 TCP closed。
  networking.firewall.interfaces.tailscale0.allowedTCPPorts = [
    8082
    # 与 tailnet ACL 共用 lib/infra-ports.nix 的常量，防止两处漂移。
    ports.magpiePort
  ];

  services = {
    caddy = {
      enable = true;
      openFirewall = false;
      configFile = pkgs.writeText "Caddyfile" (builtins.readFile ./Caddyfile);
    };

    # 9router dashboard on the tailnet:
    #   Tailscale Service svc:9router is defined in
    #   infra/stacks/homelab/tailscale/tailnet (tailscale_service.ninerouter).
    #   This host advertises tcp:80 -> http://127.0.0.1:20228, so the URL is
    #   http://9router.tailf19540.ts.net/
    #   Note: the current NixOS module emits HTTP (no TLS termination) for
    #   Service endpoints (nixpkgs#530174).
    tailscale.serve = {
      enable = true;
      services = {
        "9router".endpoints."tcp:80" = "http://127.0.0.1:20228";
        # Tailscale Service svc:nezha is defined in
        # infra/stacks/homelab/tailscale/tailnet (tailscale_service.nezha).
        # URL: http://nezha.tailf19540.ts.net/
        "nezha".endpoints."tcp:80" = "http://127.0.0.1:${toString config.modules.infra.nezha.hub.port}";
      };
    };

    cron = {
      enable = true;
      mailto = "";
      systemCronJobs = [
        "0 3 * * * ${userMeta.username} nu /home/${userMeta.username}/.cntr/backup-pgsql.nu axonhub"
      ];
    };
  };
}
