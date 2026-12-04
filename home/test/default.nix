# Placeholder second user (LUC-645 Phase 5).
#
# Purpose: keep den's multi-user capability EXERCISED so it cannot silently rot,
# and give a second, deliberately-different home to prove per-user isolation.
#
# Deliberately minimal and intentionally DIFFERENT from the primary user:
#   - bash instead of zsh
#   - a tiny package set
#   - its own stateVersion anchor
# Do not grow this into a real profile; if a real second user is ever needed,
# copy the shape and give it a real name.
{ pkgs, ... }:
{
  home = {
    username = "test";
    homeDirectory = "/home/test";
    stateVersion = "26.05";
  };

  programs = {
    home-manager.enable = true;
    bash = {
      enable = true;
      shellAliases = {
        hello = "echo hello from the test user";
      };
    };
    # zsh is intentionally NOT enabled here (primary user has it) — it is the
    # cheapest visible proof that the two homes are independent.
  };

  home.packages = [ pkgs.hello ];
}
