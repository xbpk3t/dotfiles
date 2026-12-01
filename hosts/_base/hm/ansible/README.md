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

The playbook uses `ansible.posix.authorized_key`. `pkgs.ansible` ships it; on
other control nodes install the declared collection:

```bash
ansible-galaxy collection install -r hosts/_base/hm/ansible/requirements.yml
```

## Tags

Tags are **task-level**; the play itself has no tags. Run without tags for the
full apply. `--tags restore` runs the recovery subset; using a single functional
tag such as `build` or `verify` is for debugging and may assume its prerequisite
tasks already ran. `always` tasks (preflight) run regardless.

| Tag | Tasks |
|---|---|
| `always` | preflight (Linux/systemd/expected user/home/uid/runtime) |
| `bootstrap` | nix-portable store/binary, `/nix` symlink validation, `nix*` wrappers |
| `user-manager` | `libpam-systemd` fallback, `/run/user/<uid>`, linger, `user@<uid>` |
| `authorized-keys` | manage `hm_authorized_keys` with `exclusive: true` |
| `build` | tar/unpack/nix build |
| `activate` | record generation, HM activate |
| `system-extras` | shell, `/usr/local/bin` herdr links |
| `verify` | hc/herdr-core, user manager, optional Nezha user unit, secret render |
| `restore` | same play with `--tags restore` (bootstrap + user-manager + keys + build/activate + verify) |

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
* `hm_nezha_user` — start/verify the Nezha user unit; must match the node's
  `modules.hm.nezha.enable` and the unit path.
* `hm_authorized_keys` — managed keys with `exclusive: true`. The platform key
  (`hermes-workbench-client` for lightvela) MUST be in the list; removing any
  other key revokes it on the next `authorized-keys` run. `bootstrap.sh
  --ssh-key` remains first-contact, but a key not listed here is removed by the
  next run.

## Recovery after a platform image reset

```bash
task nix:hm:restore
# or: ansible-playbook ... --tags restore
```

`--tags restore` runs the same playbook tasks: preflight, `/nix`/wrappers,
user manager/linger, `authorized_keys`, build, activate, system extras, and
verify. There is no separate restore shell. If SSH/Python is unavailable, run
`bootstrap.sh` manually once connectivity is back, then this playbook. The
platform must have started the workbench first; `reboot` inside the
systemd-nspawn container does not auto-start it.

## Scope

- hm-only; do not point this at NixOS or sm-vps hosts.
- Current implementation targets Linux + systemd + persistent home + **root**.
  Non-root/sudo is not implemented yet; do not assume it works.
- `libpam-systemd`/`user@0` is the same hm-only system-level change as
  `bootstrap.sh --user-manager`.
- Nezha is the HM user unit (`home/hm/nezha.nix`); there is no system-unit
  fallback.
- `herdr-core` package/config wrappers remain on the bootstrap path; this
  playbook does not rebuild herdr-core, and HM only owns its config file.
