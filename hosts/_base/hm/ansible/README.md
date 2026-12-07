# hm Ansible

Target-only Ansible for vendor-managed `kind = "home"` PAs.

## Boundary

Nix owns the desired home state (`homeConfigurations.<node>`, `home/hm`). This
playbook owns the runtime transitions Nix cannot perform: `/nix` visibility,
nix-portable wrappers, user manager/linger, `authorized_keys`, build/activate,
and optional shell/link fallbacks. tailscaled, sshd, and network are not
managed by this playbook; tailscaled may be agent-installed rather than
platform-provided.

The PA builds its own HM generation with `nix-portable`; Ansible does not build
on dev/agt and does not transfer a 778MB closure. It does not support a
system-Nix-only PA.

Network: the build runs through the PA's own mihomo TUN (`home/hm/mihomo.nix`)
when it exists. `github.com`/`githubusercontent.com` and `cache.nixos.org`
match the Manual proxy rules; CN destinations (including mirrors) go direct
via `GEOIP,CN`. PAs with direct GitHub/cache access need no proxy. For PAs
with neither TUN nor direct access, set `hm_build_proxy`; otherwise no proxy
env is injected.

The first install is special: the generation that installs mihomo cannot use
it yet. Run `task nix:hm:first-contact NODES=<node>` with an operator key (or
`--ask-pass` when the platform allows password auth); it installs nix-portable

- herdr-core through the agt proxy (`http://100.66.22.92:7890`), falling back
to direct egress if the proxy is unreachable. It also uploads the sops age key
from `hm_age_key_src` (control node path; never in the repo) and, when
`hm_ts_authkey_src` is set, installs/joins tailscale. After that, plain
`task nix:deploy:hm` works. The PA's sshd may be key-only or password-enabled;
first contact needs an authorized key, password, or platform console. No
closure-transfer fallback.

## Usage

From the repo root (Mac or agt; both have ansible + SSH to the PA):

```bash
task nix:hm:first-contact NODES=hm-lightvela -- --ask-pass          # password-enabled PA
task nix:hm:first-contact NODES=hm-lightvela -- --private-key ~/.ssh/id_ed25519
task nix:deploy:hm               # hm track: multi-select ansible-hm nodes
task nix:hm:apply                # hm-only: all ansible-hm nodes
task nix:hm:apply NODES=<node>
```

`first-contact` is B-only: nix-portable/herdr download through the agt proxy.
`NODES` is required; the inventory is generated from `.#deployRoutes`, not the
static `hm.ini`. Use an authorized key, `--ask-pass` when the platform allows
it, or the platform console.

The inventory is generated from flake `.#deployRoutes` (`host`/`sshUser` from
`hosts/hm/<node>/meta.nix`), for both `first-contact` and the main playbook.
`inventory/hm.ini` is only a manual override (`INVENTORY=...`); the raw command
still works:

```bash
ansible-playbook -i hosts/_base/hm/ansible/inventory/hm.ini \
  hosts/_base/hm/ansible/bootstrap.yml
```

The build source is the current dotfiles tree (`hm_source` in
`group_vars/hm.yml`). It is tarred on the control node, copied to
`{{ hm_home }}/hm-build` on the PA, built there, and activated.

Authorized keys are managed as a marker block in `~/.ssh/authorized_keys`
(`# BEGIN/END ANSIBLE MANAGED HM KEYS`); no extra Ansible collection is needed.
Keys outside the block (the operator's first-contact SSH key) are not removed
by the playbook.

## Tags

Tags are **role-level**: each `import_role` in `bootstrap.yml` carries the tag
list for every task in that role; the play itself has no tags. Run without tags
for the full apply. `--tags restore` runs the recovery subset; using a single
functional tag such as `build` or `verify` is for debugging and may assume its
prerequisite tasks already ran. `always` tasks (preflight) run regardless.

| Tag | Tasks |
|---|---|
| `always` | preflight (Linux/systemd/expected user/home/uid/runtime) |
| `bootstrap` | nix-portable store/binary, `/nix` symlink validation, `nix*` wrappers |
| `user-manager` | `libpam-systemd` fallback, `/run/user/<uid>`, linger, `user@<uid>` |
| `authorized-keys` | replace the marked `hm_authorized_keys` block |
| `build` | tar/unpack/nix build |
| `activate` | record generation, HM activate |
| `system-extras` | shell, `/usr/local/bin` herdr links |
| `verify` | hc/herdr-core, user manager, optional Nezha user unit, secret render |
| `restore` | same play with `--tags restore` (bootstrap + user-manager + keys + build/activate + verify) |

## Roles

`bootstrap.yml` is one play; `import_role` keeps the phases in separate files
while sharing facts/registered vars (`hm_build_result`) inside the play:

```text
roles/hm_preflight      user uid/home/runtime preflight
roles/hm_bootstrap      nix-portable store/binary, /nix, wrappers
roles/hm_user_manager   pam/apt, runtime dir, linger, user@uid
roles/hm_authorized_keys  marker block
roles/hm_build          mihomo egress, tar/unpack, nix build
roles/hm_activate       legacy cleanup, record generation, activate
roles/hm_system_extras  shell, herdr links
roles/hm_verify         hc/herdr-core, user manager, Nezha, debug
```

`deploy.nu` and the Taskfile main entry still call `bootstrap.yml`.

## Variables

Group defaults live in `group_vars/hm.yml`; per-node overrides in
`host_vars/<node>.yml`:

- `hm_user`, `hm_home`, `hm_uid` — platform user facts (sync `meta.nix`
  `ssh.user`); `hm_runtime_dir` follows `hm_uid`.
- `hm_user_manager` — enable user manager/linger (required for sops/mihomo/
  atuin/nezha user services).
- `hm_install_pam` — try apt `libpam-systemd` when missing; best-effort, never
  aborts.
- `hm_system_extras_set_shell` — change the platform user shell to zsh
  (system-level).
- `hm_herdr_links` — link `hc`/`herdr-core` into `/usr/local/bin`.
- `hm_legacy_cleanup` — one-time migration: remove legacy bootstrap regular
  herdr/nezha configs before activation. Enable only on nodes that had the old
  bootstrap path.
- `hm_authorized_keys` — managed marker block. The platform key
  (`hermes-workbench-client` for lightvela) MUST be in the list; removing a key
  revokes it on the next `authorized-keys` run. Keys outside the marker block
  (the operator's first-contact SSH key) are not managed.

## Recovery after a platform image reset

```bash
task nix:hm:restore
# or: ansible-playbook ... --tags restore
```

`--tags restore` runs the same playbook tasks: preflight, `/nix`/wrappers,
user manager/linger, `authorized_keys`, build, activate, system extras, and
verify. There is no separate restore shell. If SSH/Python is unavailable, use
the platform console to restore connectivity/key, then run first-contact and
this playbook. The platform must have started the workbench first; `reboot`
inside the systemd-nspawn container does not auto-start it.

## Scope

- hm-only; do not point this at NixOS or sm-vps hosts.
- Current implementation targets Linux + systemd + persistent home + **root**.
  Non-root/sudo is not implemented yet; do not assume it works.
- `libpam-systemd`/`user@0` is the same hm-only system-level change performed
  by the `hm_user_manager` role.
- Nezha is the HM user unit (`home/hm/nezha.nix`); there is no system-unit
  fallback.
- `herdr-core` package/config wrappers remain on the bootstrap path; this
  playbook does not rebuild herdr-core, and HM only owns its config file.
