# hm Ansible

Target-only Ansible for vendor-managed `kind = "home"` PAs.

## Boundary

Nix owns the desired home state (`homeConfigurations.<node>`, `home/hm`). This
playbook owns the runtime transitions Nix cannot perform: `/nix` visibility,
nix-portable wrappers, user manager/linger, `authorized_keys`, build/activate,
and optional system-unit/shell/link fallbacks. Platform-owned daemons
(tailscaled, sshd, network) stay untouched.

The PA builds its own HM generation with `nix-portable`; Ansible does not build
on dev/agt and does not transfer a 778MB closure. It does not support a
system-Nix-only PA.

Network: the build runs through the PA's own mihomo TUN (`home/hm/mihomo.nix`).
`github.com`/`githubusercontent.com` and `cache.nixos.org` match the Manual
proxy rules; CN destinations (including mirrors) go direct via `GEOIP,CN`.
No proxy env, `NO_PROXY`, or `--option substituters` is injected.

The first install is special: the generation that installs mihomo cannot use
it yet. Bootstrap it manually from the control node with the agt proxy
(`HTTP(S)_PROXY=http://100.66.22.92:7890`, `NO_PROXY` for tailnet/private
ranges) and default substituters; after that, plain `task nix:deploy:hm`
works. The agt tailnet ACL/firewall grant for the PA stays available for this
manual fallback.

## Usage

From the repo root (Mac or agt; both have ansible + SSH to the PA):

```bash
task nix:deploy:hm               # hm track: multi-select ansible-hm nodes
task nix:hm:apply                # hm-only: all ansible-hm nodes
task nix:hm:apply NODES=<node>
```

The inventory is generated from flake `.#deployRoutes` (`host`/`sshUser` from
`hosts/hm/<node>/meta.nix`). `inventory/hm.ini` is only a manual override
(`INVENTORY=...`); the raw command still works:

```bash
ansible-playbook -i hosts/_base/hm/ansible/inventory/hm.ini \
  hosts/_base/hm/ansible/bootstrap.yml
```

The build source is the current dotfiles tree (`hm_source` in
`group_vars/hm.yml`). It is tarred on the control node, copied to
`{{ hm_home }}/hm-build` on the PA, built there, and activated.

## Tags

| Tag | Tasks |
|---|---|
| `always` | preflight (Linux/systemd/expected user) |
| `bootstrap` | nix-portable store/binary, `/nix` symlink, `nix*` wrappers |
| `user-manager` | `libpam-systemd` fallback, `/run/user/<uid>`, linger, `user@<uid>` |
| `authorized-keys` | merge `hm_authorized_keys` (platform key preserved) |
| `build` | tar/unpack/nix build |
| `activate` | record generation, HM activate |
| `system-extras` | shell, `/usr/local/bin` herdr links, optional Nezha system unit |
| `verify` | hc/herdr-core, user manager, Nezha user/system unit, secret render |
| `restore` | recovery play (`--tags restore`) |

## Variables

Group defaults live in `group_vars/hm.yml`; per-node overrides in
`host_vars/<node>.yml`:

* `hm_user`, `hm_home`, `hm_uid`, `hm_runtime_dir` — platform user facts (sync
  `meta.nix` `ssh.user`).
* `hm_user_manager` — enable user manager/linger (required for sops/mihomo/
  atuin/nezha user services).
* `hm_install_pam` — try apt `libpam-systemd` when missing; best-effort, never
  aborts.
* `hm_set_shell` — change the platform user shell to zsh (system-level).
* `hm_herdr_links` — link `hc`/`herdr-core` into `/usr/local/bin`.
* `hm_nezha_system` — install the system-unit fallback instead of the default
  HM user unit.
* `hm_authorized_keys` — fleet public keys merged with `exclusive: false`; the
  platform key is preserved. `bootstrap.sh --ssh-key` remains first-contact.

## Recovery after a platform image reset

```bash
task nix:hm:restore
# or: ansible-playbook ... --tags restore
```

This copies `restore.sh` + `nezha-agent.service` to
`{{ hm_home }}/hm-bootstrap` and runs the restore script. The playbook is the
primary path; `restore.sh` is the emergency fallback when SSH/Python is
unavailable. The platform must have started the workbench first; `reboot` inside
the systemd-nspawn container does not auto-start it.

## Scope

- hm-only; do not point this at NixOS or sm-vps hosts.
- Current implementation targets Linux + systemd + persistent home + **root**.
  Non-root/sudo is not implemented yet; do not assume it works.
- `libpam-systemd`/`user@0` is the same hm-only system-level change as
  `bootstrap.sh --user-manager`.
- Default Nezha path is the HM user unit (`home/hm/nezha.nix`); the system unit
  is an optional fallback for platforms without a user manager.
- `herdr-core` package/config wrappers remain on the bootstrap path; this
  playbook does not rebuild herdr-core, and HM only owns its config file.
