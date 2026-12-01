# Nezha agent as a Home Manager user service for hm-only PAs.
#
# The default path is a user unit: it lives in ~/.config/systemd/user, follows
# the platform user, and is recreated by HM after a platform reset. It needs
# the user manager + linger, which the Ansible bootstrap ensures.
#
# hosts/_base/hm/nezha-agent.service remains as an optional system-unit fallback
# for platforms where the user manager cannot be enabled (hm_nezha_system=1).
{
  config,
  lib,
  mylib,
  pkgs,
  ...
}:
let
  cfg = config.modules.hm.nezha;
in
{
  options.modules.hm.nezha = {
    enable = lib.mkEnableOption "Nezha agent user service";

    uuid = lib.mkOption {
      type = lib.types.str;
      description = "Stable Nezha agent UUID; generate once per host.";
    };
  };

  config = lib.mkIf cfg.enable {
    home.packages = [ pkgs.nezha-agent ];

    # Nezha agent v1 reads JSON, not YAML. The secret is rendered by sops-nix;
    # the user unit starts After=sops-nix.service so the template is available.
    sops.templates."nezha-config".content = builtins.toJSON {
      server = mylib.fleet.nezha.server;
      client_secret = config.sops.placeholder.NEZHA_AGENT_SK;
      inherit (cfg) uuid;
      tls = false;
      disable_command_execute = true;
      disable_auto_update = true;
      disable_force_update = true;
    };

    # Keep the path for manual use. force handles legacy regular files from the
    # old system-unit setup; without it HM activation can collide.
    home.file.".config/nezha/config.json" = {
      force = true;
      source = config.lib.file.mkOutOfStoreSymlink config.sops.templates."nezha-config".path;
    };

    systemd.user.services.nezha-agent = {
      Unit = {
        Description = "Nezha Agent (hm user service)";
        After = [ "sops-nix.service" ];
        Wants = [ "sops-nix.service" ];
      };

      Service = {
        ExecStart = "${pkgs.nezha-agent}/bin/nezha-agent --config ${
          config.sops.templates."nezha-config".path
        }";
        Restart = "always";
        RestartSec = 10;
      };

      Install.WantedBy = [ "default.target" ];
    };
  };
}
