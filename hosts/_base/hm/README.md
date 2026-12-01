# hosts/_base/hm

Scaffolding for `kind = "home"` vendor-managed PAs. A node lives in
`hosts/hm/<name>/`; this directory holds the shared runtime layer.

## Three layers

| Layer | Owns |
|---|---|
| Platform | boot, kernel, sshd, tailscaled, network, apt packages, platform user/keys |
| Nix (`home/hm`, `homeConfigurations.<node>`) | packages, dotfiles, shell/PATH, ssh client config, git/gh, sops templates, user services (mihomo, atuin, nezha) |
| Ansible (`hosts/_base/hm/ansible`) | runtime transitions Nix cannot do: `/nix`, nix-portable wrappers, user manager/linger, `authorized_keys`, build/activate, optional shell/link fallbacks |

Nix owns the desired home state. Ansible owns the transitions to make the
machine able to realize it. Do not move home config into Ansible; do not put
platform package/daemon management into Nix.

## Known exceptions (B design)

* **herdr-core package/wrappers** are installed by the `first-contact.yml`
  Ansible play (B: agt proxy). HM owns only `~/.config/herdr-core/config.toml`;
  if HM installed the package, `~/.nix-profile/bin/hc` would shadow the
  socket-aware wrappers in `~/.local/bin`.
* **user manager/linger** is a system-level prerequisite for sops/mihomo/atuin/
  nezha user services. Ansible ensures it; `libpam-systemd` apt is best-effort
  and never aborts.
* **nezha** is a HM user unit (`home/hm/nezha.nix`); there is no system-unit
  fallback. sops/mihomo/atuin already require the user manager, so a system
  unit would not add a usable path.
* **root-only for now**: the playbook targets Linux + systemd + persistent home
  + root. Non-root/sudo is not implemented; do not assume it works.
* **fleet master age key** lives under the platform user's home and can decrypt
  all fleet secrets. If the PA is decommissioned or untrusted, remove it and
  rotate the fleet key (separate security issue, not this scaffolding).

## Onboarding a new node

1. `hosts/hm/<name>/{meta.nix,home.nix,README.md}` with `kind = "home"`,
   `system`, `stateVersion`, `tailscale.ip`, `ssh.user`; `ssh.host` should be
   the tailnet MagicDNS name when possible.
2. `topology.nix`: `manualNodes` entry; the `missingNonNixos` assert requires
   every non-NixOS fleet node to be covered.
3. `hosts/_base/hm/ansible/host_vars/<name>.yml`: only the real overrides
   (non-root user/home/uid, `hm_authorized_keys` including the platform key,
   system flags). Nezha is detected from the HM unit file, not a flag.
4. If the node is on the tailnet: terranix device tags/ACL; regenerate
   `generated.tf.json` with `task tf:terranix`. Do not hand-edit it.
5. `home/hm` imports are shared; enable only the per-node services/secrets it
   needs (`modules.hm.nezha`, `home/hm/mihomo.nix`, `secrets/default.nix`).

This is not a zero-edit onboarding: topology and host_vars are part of it.

## Entry points

```bash
task nix:deploy:hm                 # multi-select ansible-hm nodes
task nix:hm:apply NODES=<node>     # all or selected
task nix:hm:restore NODES=<node>   # platform reset recovery
```

`first-contact.yml` is first-contact only (nix-portable + herdr package/wrappers
through the agt proxy; the operator supplies an authorized key/console
credential). Platform-reset recovery is the normal Ansible playbook with
`--tags restore`; there is no separate restore shell. If SSH/Python is broken,
use the platform console, then first-contact + the main playbook.

See `ansible/README.md` for tags, variables, and the exact task split.
