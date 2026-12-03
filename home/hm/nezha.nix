# Nezha agent as a Home Manager user service for hm-only PAs.
#
# The default path is a user unit: it lives in ~/.config/systemd/user, follows
# the platform user, and is recreated by HM after a platform reset. It needs
# the user manager + linger, which the Ansible bootstrap ensures.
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

    # The sops template is rendered at activation time; create the symlink
    # there instead of home.file + mkOutOfStoreSymlink. The latter adds the
    # rendered path to the build sandbox as an input, so a fresh PA fails
    # before sops has ever rendered it (unable to start build process).
    home.activation.nezhaConfig = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      run mkdir -p "$HOME/.config/nezha"
      run ln -sf ${
        lib.escapeShellArg (toString config.sops.templates."nezha-config".path)
      } "$HOME/.config/nezha/config.json"
    '';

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
