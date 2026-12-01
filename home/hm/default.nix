{
  config,
  hostMeta,
  lib,
  mylib,
  ...
}:
{
  imports = [
    # herdr-core config only. The package/wrappers stay on the first-contact
    # bootstrap path: ~/.nix-profile/bin/hc would shadow the socket-aware
    # wrappers in ~/.local/bin and break herdr-app's socket selection.
    (mylib.relativeToRoot "home/hm/herdr-core.nix")

    # Nezha is a user service by default (system unit is an optional fallback).
    (mylib.relativeToRoot "home/hm/nezha.nix")

    # home/core: curated for vendor PAs. No db/ms/cntr/taskfile; those are
    # either unconditional package sets or tied to the dotfiles path.
    (mylib.relativeToRoot "home/core/init.nix")
    (mylib.relativeToRoot "home/core/kernel")
    (mylib.relativeToRoot "home/core/langs")
    (mylib.relativeToRoot "home/core/devops/btop.nix")
    (mylib.relativeToRoot "home/core/devops/fetch.nix")
    (mylib.relativeToRoot "home/core/devops/git.nix")
    (mylib.relativeToRoot "home/core/devops/gh.nix")
    (mylib.relativeToRoot "home/core/devops/journalctl.nix")
    (mylib.relativeToRoot "home/core/devops/lazygit.nix")
    (mylib.relativeToRoot "home/core/devops/ssh.nix")
    (mylib.relativeToRoot "home/core/devops/worktrunk.nix")
  ];

  # Platform user is a fleet fact (meta.nix ssh.user); do not duplicate it
  # in every host's home.nix. home/core/init.nix derives homeDirectory.
  home.username = lib.mkForce hostMeta.ssh.user;

  # bootstrap.sh writes ~/.local/bin wrappers; HM owns PATH so the script no
  # longer has to append a block to .profile/.bashrc/.zshrc.
  home.sessionPath = [ "${config.home.homeDirectory}/.local/bin" ];

  # Tailnet SSH entries only; GitHub identity/key stays off (option default).
  modules.devops.ssh.enable = true;
}
