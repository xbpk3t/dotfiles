# hosts/hm

`hm` is the **home-manager-only** group for machines whose OS we do not
control: vendor-provided PA workbenches, managed containers, and similar
substrates.

A node here:

- has `kind = "home"` in `meta.nix`;
- produces only `homeConfigurations.<node>`;
- produces no `nixosConfigurations`, no `systemConfigs`, and no
  `deploy.nodes`;
- is delivered by the `ansible-hm` track (`task nix:hm:apply`): Nix builds
  the home generation, Ansible performs the runtime bootstrap/activation on the
  PA.

Node naming follows the fleet path convention:

```text
hosts/hm/lightvela  ->  hm-lightvela
hosts/hm/<machine>  ->  hm-<machine>
```

## Layout

```text
hosts/hm/
  lightvela/
    meta.nix      # kind = "home"; system; stateVersion; tailscale/ssh facts
    home.nix      # per-machine identity + imports home/hm
    README.md     # machine-specific constraints/status

home/hm/
  default.nix     # shared HM profile; per-node modules opt-in
  nezha.nix       # Nezha HM user unit
  mihomo.nix      # mihomo HM user unit

hosts/_base/hm/
  README.md       # Nix/Ansible/platform boundary + onboarding checklist
  ansible/
    bootstrap.yml       # one play + roles (build/activate/verify)
    first-contact.yml   # B-only nix-portable/herdr via agt proxy
    roles/              # hm_* roles
    group_vars/ host_vars/
```

<!--
DELETED(2026-12): 删掉 hm-aliyun 节点（hosts/hm/aliyun/ + ansible host_vars + topology/terranix 条目）。
why:     Aliyun PA 实例被厂商回收，机器已不存在，tailnet 里也没有 aliyun-local 设备。
替代品: 无（hm-lightvela 仍是唯一的 hm 节点）。
恢复:   git revert 删掉它的那个 commit；若 PA 重新开通，还需在 tailnet 重新 join 并补 host_vars/hm-aliyun.yml。
-->

## Adding a new hm node

Create `hosts/hm/<name>/{meta.nix,home.nix,README.md}` with `kind = "home"`,
`system`, `stateVersion`, `tailscale.ip`, `ssh.user`, then follow the onboarding
checklist in `hosts/_base/hm/README.md` (topology, host_vars, terranix, modules).

`lib/fleet` derives `deployDriver = "ansible-hm"` from `kind = "home"`; the
node appears in `task nix:hm:apply` via `.#deployRoutes`; the Ansible
inventory is generated from the same route facts. This is not a zero-edit
onboarding (topology/host_vars are part of it).

## Build / apply (hm-only)

```bash
task nix:hm:first-contact NODES=<node> -- --private-key ~/.ssh/id_ed25519
task nix:hm:apply NODES=<node>
task nix:hm:apply                  # all ansible-hm nodes
task nix:hm:restore NODES=<node>   # platform-reset recovery
```

The PA builds `homeConfigurations.<node>` with nix-portable, then activates.
Build egress uses the PA's own mihomo TUN when present, direct GitHub/cache
when available, or `hm_build_proxy` as a per-host fallback; no dev-built
778MB closure transfer. First contact uploads the age key and joins tailscale
when local key paths are supplied.

`herdr-core` package/wrappers remain on the bootstrap path; HM owns the config
file only. `nezha` is a HM user unit; there is no system-unit fallback.
Platform-reset recovery is `task nix:hm:restore` (Ansible `--tags restore`)
only when the platform home survives. A whole-disk platform reset requires
first-contact + tailscale + age key again.

See `hosts/_base/hm/README.md` for the boundary and exceptions.

## Why not `hosts/_base/sm-vps/ansible`?

`hosts/_base/sm-vps/ansible` is a **system bootstrap** for a real Debian/Ubuntu VM
that we control through root: it creates `luck`, installs system Nix, pushes
the fleet age key, manages Tailscale, and hardens sshd. On a vendor PA those
assumptions are wrong and the sshd/Tailscale steps can lock us out. The `hm`
group therefore uses a separate, user-level bootstrap. Do not reuse or move
the sm-vps playbook.

The aliyun POC (node since removed) confirmed this: the sm firewall would cut
the platform services on 3000/3001/49983/8931, and sshd/userborn/tailscale
modules conflict with platform ownership. sm-vps is not a drop-in for a vendor PA.
