# hosts/hm

`hm` is the **home-manager-only** group for machines whose OS we do not
control: vendor-provided PA workbenches, managed containers, and similar
substrates.

A node here:

- has `kind = "home"` in `meta.nix`;
- produces only `homeConfigurations.<node>`;
- produces no `nixosConfigurations`, no `systemConfigs`, and no
  `deploy.nodes`;
- is delivered by the `ansible-hm` track (`task nix:deploy:hm`): Nix builds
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
  herdr-core.nix  # config-only; package/wrappers stay on bootstrap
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

## Adding a new hm node

Create `hosts/hm/<name>/{meta.nix,home.nix,README.md}` with `kind = "home"`,
`system`, `stateVersion`, `tailscale.ip`, `ssh.user`. Then:

- add a `topology.nix` `manualNodes` entry (the `missingNonNixos` assert
  requires it);
- add `hosts/_base/hm/ansible/host_vars/<name>.yml` for user/home/uid,
  `hm_authorized_keys`, `hm_nezha_user`, and system flags;
- if the node is on the tailnet, update terranix device tags/ACL and run
  `task tf:terranix`;
- import the needed `home/hm` modules/`secrets` in the node's `home.nix`.

`lib/fleet` derives `deployDriver = "ansible-hm"` from `kind = "home"`; the
node appears in `task nix:deploy:hm` via `.#deployRoutes`; the Ansible
inventory is generated from the same route facts. This is not a zero-edit
onboarding (topology/host_vars are part of it).

## Build / apply (hm-only)

```bash
task nix:hm:first-contact -- --private-key ~/.ssh/id_ed25519  # fresh/reset PA
task nix:hm:apply NODES=<node>
task nix:deploy:hm                 # multi-select
task nix:hm:restore NODES=<node>   # platform-reset recovery
```

The PA builds `homeConfigurations.<node>` with nix-portable, then activates.
Build egress goes through the PA's own mihomo TUN (GitHub and
`cache.nixos.org` via the Manual proxy rules, CN mirrors direct); no
dev-built 778MB closure transfer. The one-time bootstrap before mihomo
existed ran manually through the agt proxy.

`herdr-core` package/wrappers remain on the bootstrap path; HM owns the config
file only. `nezha` is a HM user unit; there is no system-unit fallback.
Platform-reset recovery is `task nix:hm:restore` (Ansible `--tags restore`).

See `hosts/_base/hm/README.md` for the boundary and exceptions.

## Why not `hosts/sm-vps/ansible`?

`hosts/sm-vps/ansible` is a **system bootstrap** for a real Debian/Ubuntu VM
that we control through root: it creates `luck`, installs system Nix, pushes
the fleet age key, manages Tailscale, and hardens sshd. On a vendor PA those
assumptions are wrong and the sshd/Tailscale steps can lock us out. The `hm`
group therefore uses a separate, user-level bootstrap. Do not reuse or move
the sm-vps playbook.
