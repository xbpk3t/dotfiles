{
  lib,
  config,
  pkgs,
  inputs,
  ...
}:
let
  cfg = config.modules.desktop.kernel;
  system = pkgs.stdenv.hostPlatform.system;

  # Keep the kernel choice in one place so a host only flips `variant`.
  # `default` intentionally assigns nothing: the nixpkgs kernel remains the
  # baseline, and every experiment is one line away from being rolled back.
  kernelPackages = {
    default = pkgs.linuxPackages;
    xanmod = pkgs.linuxPackages_xanmod;
    zen = pkgs.linuxPackages_zen;
    cachyos = pkgs.linuxPackagesFor inputs.chaotic.packages.${system}.${cfg.cachyosVariant};
  };
in
{
  options.modules.desktop.kernel = {
    variant = lib.mkOption {
      type = lib.types.enum [
        "default"
        "xanmod"
        "zen"
        "cachyos"
      ];
      default = "default";
      description = ''
        Desktop kernel variant. `default` leaves nixpkgs' kernel untouched.
        xanmod and zen come from nixpkgs; cachyos comes from the `chaotic`
        input (nyx) and requires that input to be present.

        The phase-4 comparison order is xanmod first (6.18 line, closest to
        the default kernel), then zen (7.x), then cachyos. linuxPackages_lqx
        was removed from nixpkgs and is not an option.
      '';
    };

    cachyosVariant = lib.mkOption {
      type = lib.types.enum [
        "linux_cachyos"
        "linux_cachyos-bore"
        "linux_cachyos-eevdf"
        "linux_cachyos-lts"
        "linux_cachyos-lto"
        "linux_cachyos-rt-bore"
      ];
      default = "linux_cachyos";
      description = "Nyx kernel package used when variant = \"cachyos\".";
    };
  };

  config = lib.mkIf (cfg.variant != "default") {
    # mkDefault so a host can still override without mkForce.
    boot.kernelPackages = lib.mkDefault kernelPackages.${cfg.variant};
  };
}
