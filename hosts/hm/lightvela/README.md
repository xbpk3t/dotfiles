# hm-lightvela

Vendor-managed Vela workbench (`lightvela`).

| Field | Value |
|---|---|
| Tailnet node | `hermes-wb` |
| Tailnet IP | `100.119.114.58` (current device; old `100.72.194.36` was deleted) |
| Substrate | systemd-nspawn container on a KVM host |
| Root filesystem | overlayfs, platform-managed |
| Persistent paths | `/root` / `/home` / `/var/lib/docker` on `/dev/vdb` |

## What we control

- **Cannot** flash NixOS, change boot/kernel, or manage the platform OS.
- **Cannot** use sm-vps/system-manager: sshd, systemd, users, and Tailscale
  belong to the platform.
- **Can** run nix-portable + Home Manager under the platform home, and use
  `systemd --user` for sops/mihomo/atuin/nezha when the user manager/linger is
  available.

## Current state (2026-12-01)

The PA is online at `100.119.114.58` / `tag:vps + tag:hm` and deployed with the
C-Ansible/B generation:

- `/nix` -> `/root/.nix-portable/nix`; HM generation recorded at
  `/root/.hm-generation`; `Linger=yes`.
- HM user units `mihomo`, `nezha-agent`, `atuin-daemon` are active;
  `sops-nix.service` is the one-shot activation (inactive after success).
- `~/.config/herdr-core/config.toml` is now a Nix-owned symlink; legacy
  bootstrap config is removed by the playbook.
- `/usr/local/bin/{hc,herdr-core}` links exist; `hc server status` reports
  `keeps_running_after_logout: true`.
- The **system** `nezha-agent.service` is absent; the HM user unit is the only
  Nezha path.
- `/root/.config/sops/age/keys.txt` (fleet master key) is present.
- The platform `hermes-software-restore.service` remains failed/degraded, so
  apt/systemd package state is still platform-owned and may be unreliable;
  this is not managed by the repo.

LUC-610 follow-up deployed `tag:hm` + `hm_join`, removed the per-host ACL
alias/`hmPaIp`, and changed agt to allow 7890 from `tailscale0` (ACL
`tag:hm → agt:7890`). The agt host was deployed; PA→agt proxy returns 200.
`first-contact.yml` replaced `bootstrap.sh`; it is idempotent on this PA.
`tf:plan` is clean.

## Design

Nix owns the home state (`homeConfigurations.hm-lightvela` + `home/hm`). The
Ansible `ansible-hm` playbook owns runtime transitions: `/nix`, nix-portable
wrappers, user manager/linger, `authorized_keys`, build/activate. Platform
daemons (tailscaled, sshd, network) are untouched.

Per-node facts:

- `meta.nix`: `ssh.user = "root"`, `ssh.host = "hermes-wb"` (MagicDNS);
  `home/hm/default.nix` derives `home.username` from `ssh.user`.
- `home.nix`: imports `home/hm`, `secrets/default.nix`, mihomo, and enables
  `modules.hm.nezha`; no `home.username`/root path duplication.
- `hosts/_base/hm/ansible/host_vars/hm-lightvela.yml`: only the real overrides
  (`hm_install_pam`, `hm_authorized_keys` with the platform key); Nezha is
  detected from the HM unit file, not a flag.

Nezha is the HM user unit (`home/hm/nezha.nix`); there is no system-unit
fallback.

herdr-core package/wrappers are installed by the `first-contact.yml` Ansible
play (B: agt proxy). HM owns only `~/.config/herdr-core/config.toml`; if HM
installed the package, `~/.nix-profile/bin/hc` would shadow the socket-aware
wrappers.

## Activate / restore

```bash
task nix:deploy:hm                  # multi-select ansible-hm nodes
task nix:hm:apply NODES=hm-lightvela
task nix:hm:restore NODES=hm-lightvela
```

The playbook tags are documented in `hosts/_base/hm/ansible/README.md`.
Platform-reset recovery is `task nix:hm:restore` (Ansible `--tags restore`);
if SSH/Python is unavailable, use the platform console, then
`task nix:hm:first-contact` with an authorized key and retry.

## Security notes

- The PA holds the fleet master age key; if the machine is decommissioned or
  becomes untrusted, remove the key and rotate/re-encrypt fleet secrets.
- The device is `tag:vps`; if it should not retain vps-role tailnet access,
  deauth/remove the tag or move it to a dedicated minimal tag.
- The platform key `hermes-workbench-client` must stay in `authorized_keys`;
  the Ansible marker block manages keys; the operator's first-contact SSH key
  is outside the block.
