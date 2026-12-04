{
  lib,
  config,
  ...
}:
let
  cfg = config.modules.desktop.scx;
in
{
  options.modules.desktop.scx = {
    enable = lib.mkEnableOption "sched_ext scheduler via scx-loader";

    scheduler = lib.mkOption {
      type = lib.types.str;
      default = "scx_bpfland";
      description = ''
        Default sched_ext scheduler. Common choices:
          scx_bpfland — interactive/desktop
          scx_lavd    — latency-critical (games/audio/video)
          scx_eevdf   — close to the kernel default, useful as a baseline
          scx_rusty   — throughput-oriented
        The value is validated by services.scx-loader against the schedulers
        shipped in pkgs.scx.rustscheds, so a typo fails evaluation instead of
        silently falling back.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    # scx-loader also asserts the kernel is >= 6.12 (sched_ext). The default
    # nixpkgs kernel here is 6.18; keep that assertion as the single check
    # instead of duplicating it in this module.
    services.scx-loader = {
      enable = true;
      config.default_sched = cfg.scheduler;
    };
  };
}
