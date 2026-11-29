# hm Ansible

Target-only Ansible for vendor-managed `kind = "home"` PAs.

The PA builds its own HM generation with `nix-portable`; Ansible does not build
on dev/agt and does not transfer a 778MB closure. The playbook requires
`/root/.local/bin/nix-portable` and creates the four `nix*` command wrappers
itself, so a PA bootstrapped with `bootstrap.sh` does not need the manual Path 0
wrapper step. It does not support a system-Nix-only PA.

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
task nix:hm:apply NODES=hm-lightvela
```

The inventory is generated from flake `.#deployRoutes` (`host`/`sshUser` from
`hosts/hm/<node>/meta.nix`), so a new `hosts/hm/<name>/` node needs no
inventory edit. `inventory/hm.ini` is only a manual override
(`INVENTORY=...`); the raw command still works:

```bash
ansible-playbook -i hosts/_base/hm/ansible/inventory/hm.ini \
  hosts/_base/hm/ansible/bootstrap.yml
```

The build source is the current dotfiles tree (`hm_source` in
`group_vars/hm.yml`). The source is tarred on the control node, copied to
`/root/hm-build` on the PA, built there, and activated.

Recovery after a platform image reset:

```bash
task nix:hm:restore
# or: ansible-playbook ... --tags restore
```

This copies `restore.sh` + `nezha-agent.service` to `/root/hm-bootstrap` and
runs the restore script. The platform must have started the workbench first;
`reboot` inside the systemd-nspawn container does not auto-start it.

## Scope

- hm-only; do not point this at NixOS or sm-vps hosts.
- `libpam-systemd`/`user@0` is the same hm-only system-level change as
  `bootstrap.sh --user-manager`.
- `herdr-core` remains on its existing closure/wrapper path; this playbook does
  not rebuild herdr-core.
