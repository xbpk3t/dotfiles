# hosts/_base/hm

Scaffolding for `kind = "home"` vendor-managed PAs. A node lives in
`hosts/hm/<name>/`; this directory holds the shared runtime layer.

## Three layers

| Layer | Owns |
|---|---|
| Platform | boot, kernel, sshd, network, apt packages, platform user/keys; tailscaled is agent-installed, not platform-provided |
| Nix (`home/hm`, `homeConfigurations.<node>`) | packages, dotfiles, shell/PATH, ssh client config, git/gh, sops templates, user services (mihomo, atuin, nezha) |
| Ansible (`hosts/_base/hm/ansible`) | runtime transitions Nix cannot do: `/nix`, nix-portable wrappers, user manager/linger, `authorized_keys`, build/activate, optional shell/link fallbacks, tailscale install/join when a local auth key is supplied |

Nix owns the desired home state. Ansible owns the transitions to make the
machine able to realize it. Do not move home config into Ansible; do not put
platform package/daemon management into Nix.

## Known exceptions (B design)

* **herdr-core package/wrappers** are installed by the `first-contact.yml`
  Ansible play (B: agt proxy). HM owns only `~/.config/herdr-core/config.toml`;
  if HM installed the package, `~/.nix-profile/bin/hc` would shadow the
  socket-aware wrappers in `~/.local/bin`.
* **user manager/linger** is a system-level prerequisite for sops/mihomo/atuin/
  nezha user services. `loginctl` can be broken on Ubuntu 22.04/systemd 249
  (no `systemd-userdbd`); the role writes the linger marker directly and starts
  `user@<uid>` instead of failing.
* **tailscale** is agent-installed, not platform-provided. `hm_tailscale`
  installs the package (Debian/Ubuntu) and joins with a local
  `hm_ts_authkey_src`; an already-joined PA is untouched.
* **age key** is uploaded from `hm_age_key_src` on the control node; it is
  never stored in the repo.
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
   the tailnet MagicDNS name when possible; set `tailscale.hostname` when the
   platform's device name differs from the fleet node name.
2. `topology.nix`: `manualNodes` entry; the `missingNonNixos` assert requires
   every non-NixOS fleet node to be covered.
3. `hosts/_base/hm/ansible/host_vars/<name>.yml`: `hm_authorized_keys`
   (operator keys, plus the platform key if one exists), `hm_install_pam`,
   `hm_system_extras_set_shell` (false for the first validation), and any
   per-host egress (`hm_build_proxy`). Nezha is detected from the HM unit file.
4. If the node is on the tailnet: terranix device tags/ACL; regenerate
   `generated.tf.json` with `task tf:terranix`. Do not hand-edit it.
5. `home/hm` imports are shared; enable only the per-node services/secrets it
   needs (`modules.hm.nezha`, `home/hm/mihomo.nix`, `secrets/default.nix`).
6. First contact: `task nix:hm:first-contact NODES=<node>`. The inventory is
   generated from `.#deployRoutes`; use `--ask-pass` only if the platform
   allows password auth. Provide `hm_age_key_src` (defaults to the control
   node's sops key) and `hm_ts_authkey_src` (optional; already-joined PAs skip).

**Support contract:** Linux + systemd + root + persistent writable `hm_home` +
x86_64 + Debian/Ubuntu. Within that contract, onboarding is host data only
(meta/home/host_vars/topology/terranix). Non-root, non-systemd, ephemeral home,
RHEL/dnf, and ARM are separate platform-class issues; `hm_preflight` fails
early for them.

## Entry points

```bash
task nix:hm:first-contact NODES=<node> -- --private-key ~/.ssh/id_ed25519
task nix:deploy:hm                 # multi-select ansible-hm nodes
task nix:hm:apply NODES=<node>     # all or selected
task nix:hm:restore NODES=<node>   # platform reset recovery
```

`first-contact.yml` is first-contact only (nix-portable + herdr package/wrappers
through the agt proxy, with a direct-egress fallback; the operator supplies an
authorized key/console credential). It also uploads the age key and joins
tailscale when local key paths are supplied. Platform-reset recovery is the
normal Ansible playbook with `--tags restore` **only when the platform home
survives**. If the platform resets the whole disk (e.g. aliyun), re-run
first-contact, reinstall/re-join tailscale, and re-upload the age key. If
SSH/Python is broken, use the platform console, then first-contact + the main
playbook.

See `ansible/README.md` for tags, variables, and the exact task split.
