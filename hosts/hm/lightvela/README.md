# hm-lightvela

Vendor-managed Vela workbench (`lightvela`).

| Field | Value |
|---|---|
| Tailnet node | `hermes-wb` |
| Tailnet IP | `100.121.173.110` (current device; old `100.72.194.36` was deleted) |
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

The PA is online at `100.121.173.110` / `tag:vps`. After the last platform reset
it is only partially restored:

- `/nix` is missing; HM/user unit targets under `/nix/store` are unavailable.
- `user@0` is active but `Linger=no`; `atuin/mihomo/sops-nix` user unit files
  are `bad` until `/nix` is restored.
- `nezha-agent.service` is absent (the HM user unit is the new default).
- `/run/user/0/secrets.d` is missing; `/root/.config/sops/age/keys.txt` (fleet
  master key) is present.
- `hermes-software-restore.service` is failed/degraded; apt may still be
  unreliable.

P6 (`LUC-606`) applies the new playbook and verifies the user units; it
requires explicit confirmation.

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
- `hosts/_base/hm/ansible/host_vars/hm-lightvela.yml`: user/home/uid,
  `hm_authorized_keys`, system flags.

The default Nezha path is the HM user unit (`home/hm/nezha.nix`). The system
unit (`hosts/_base/hm/nezha-agent.service`) is an optional fallback via
`hm_nezha_system=1`; it is root-only.

herdr-core package/wrappers remain on `bootstrap.sh` (B exception). HM owns
only `~/.config/herdr-core/config.toml`; if HM installed the package,
`~/.nix-profile/bin/hc` would shadow the socket-aware wrappers.

## Activate / restore

```bash
task nix:deploy:hm                  # multi-select ansible-hm nodes
task nix:hm:apply NODES=hm-lightvela
task nix:hm:restore NODES=hm-lightvela
```

The playbook tags are documented in `hosts/_base/hm/ansible/README.md`.
`restore.sh` is the emergency fallback when SSH/Python is unavailable.

## Security notes

- The PA holds the fleet master age key; if the machine is decommissioned or
  becomes untrusted, remove the key and rotate/re-encrypt fleet secrets.
- The device is `tag:vps`; if it should not retain vps-role tailnet access,
  deauth/remove the tag or move it to a dedicated minimal tag.
- The platform key `hermes-workbench-client` must stay in `authorized_keys`;
  the Ansible merge uses `exclusive: false`, and `bootstrap.sh --ssh-key` is
  first-contact.
