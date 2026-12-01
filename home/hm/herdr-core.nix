# herdr-core user config for hm-only PAs.
#
# Package and ~/.local/bin wrappers deliberately stay on the first-contact
# Ansible play: if HM installed herdr-core, ~/.nix-profile/bin/hc would shadow
# the socket-aware wrappers and break herdr-app's socket selection. The config
# file is pure home state, so Nix owns it.
{
  pkgs,
  ...
}:
let
  tomlFormat = pkgs.formats.toml { };
in
{
  xdg.configFile."herdr-core/config.toml" = {
    force = true;
    source = tomlFormat.generate "herdr-core-config.toml" {
      restore_screen = true;
    };
  };
}
