# hm-aliyun

Vendor-managed Aliyun PA workbench (`aliyun.local`).

| Field | Value |
|---|---|
| Tailnet node | `aliyun` |
| Tailnet IP | `100.111.181.74` |
| Substrate | KVM microVM (dragonball VMM), Ubuntu 22.04.5 |
| Root filesystem | `/dev/vda` ext4 rw, 30G, single disk |
| Persistent paths | whole `/` survives reboot; a platform reset/rebuild resets the disk |
| Console | ttyS0 serial autologin root (platform channel) |

## What we control

- **Can** run nix-portable + Home Manager under `/root`; systemd PID1 and
  `user@0` are available; `/dev/net/tun` + full caps make mihomo TUN work.
- **Cannot** flash NixOS: no kexec, empty `/boot`, no `/lib/modules`, init and
  boot are controlled by the VMM.
- **Do not** run sm-vps/system-manager here: the sm firewall would cut the
  platform services on 3000/3001/49983/8931, and sshd/userborn/tailscale
  modules conflict with platform ownership.
- **Do not** modify sshd: the platform channel currently uses root with an
  empty password (`none` authentication). `first-contact` adds the operator
  keys to `/root/.ssh/authorized_keys`; use key auth for deploys after that.

## Current state (2026-12-03, replacement PA)

The previous aliyun PA was lost and replaced; this is a fresh workbench at
`100.111.181.74` (OS hostname `aliyun.local`, MagicDNS `aliyun`).

- Fresh image: no `/nix`, no `.nix-portable`, no age key, no HM generation.
- Root has no password; `/root/.ssh` is absent. First-contact adds the
  operator keys (the agt key can currently connect via `none` auth).
- Tailscale is agent-installed, active, tags `tag:hm` + `tag:vps`.
- `loginctl` is broken on Ubuntu 22.04/systemd 249 (no `systemd-userdbd`);
  `hm_user_manager` writes the linger marker directly.
- Direct GitHub/cache egress works; mihomo TUN is available.
- First-contact/apply are pending. Profile will be minimal (`home/hm` + sops +
  mihomo + nezha); AI/langs are a follow-up.

## Deploy / recover

```bash
task nix:hm:first-contact NODES=hm-aliyun   # blank/none auth or an authorized key
task nix:hm:apply NODES=hm-aliyun
task nix:hm:restore NODES=hm-aliyun         # after platform reset, plus tailscale/age key
```

A platform reset/rebuild resets the whole disk: re-run first-contact, reinstall
or re-join tailscale, and re-upload the age key. `--tags restore` alone is not
enough.

## Security notes

- The PA holds the fleet master age key; remove/rotate it if the machine is
  decommissioned or becomes untrusted.
- Keep the platform's blank-password `none` channel intact until the platform
  confirms it can be disabled; do not harden sshd from this repo.
- The device keeps `tag:vps` for now, matching hermes-wb; review separately.
