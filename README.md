# dots

[![NixOS](https://img.shields.io/badge/NixOS-5277C3?logo=nixos&logoColor=white)](https://nixos.org)
[![flake-check](https://github.com/xbpk3t/dots/actions/workflows/flake-check.yml/badge.svg)](https://github.com/xbpk3t/dots/actions/workflows/flake-check.yml)
[![pre-commit](https://github.com/xbpk3t/dots/actions/workflows/pre-commit.yml/badge.svg)](https://github.com/xbpk3t/dots/actions/workflows/pre-commit.yml)
[![gate](https://github.com/xbpk3t/dots/actions/workflows/gate.yml/badge.svg)](https://github.com/xbpk3t/dots/actions/workflows/gate.yml)

<details>
<summary></summary>

![topology](https://cdn.jsdelivr.net/gh/xbpk3t/dots@topology/topology/latest.svg)

</details>

## Platform

| Component | Tool |
|---|---|
| flake | [flake-parts](https://github.com/hercules-ci/flake-parts) + [den](https://github.com/denful/den) |
| NixOS | [NixOS](https://nixos.org) |
| macOS | [nix-darwin](https://github.com/LnL7/nix-darwin) |
| non-NixOS | [system-manager](https://github.com/numtide/system-manager) |
| userspace | [home-manager](https://github.com/nix-community/home-manager) |
| nix installer | [Determinate Nix](https://github.com/DeterminateSystems/determinate) |
| portable Nix | [nix-portable](https://github.com/davhau/nix-portable) |
| non-NixOS CM | [Ansible](https://github.com/ansible/ansible) |
| pardware | [nixos-facter](https://github.com/nix-community/nixos-facter) |
| WSL | [nixos-wsl](https://github.com/nix-community/NixOS-WSL) |
| Android | [nix-android](https://github.com/devindudeman/nix-android) |

## Desktop

| Component | Tool |
|---|---|
| DE | [GNOME](https://www.gnome.org) |
| theming | [stylix](https://github.com/nix-community/stylix) |
| desktop optimize | [nyx](https://github.com/chaotic-cx/nyx) |

## Infra

| Component | Tool |
|---|---|
| IaC | [OpenTofu](https://opentofu.org) + [terranix](https://terranix.org) |
| monitoring | [Nezha](https://github.com/nezhahq/nezha) |
| mesh network | [Tailscale](https://github.com/tailscale/tailscale) |
| proxy | [sing-box](https://github.com/SagerNet/sing-box) + [mihomo](https://github.com/MetaCubeX/mihomo) |

## Tooling

| Component | Tool |
|---|---|
| topology | [nix-topology](https://github.com/oddlama/nix-topology) |
| tests | [nix-unit](https://github.com/nix-community/nix-unit) |

## CICD

| Component | Tool |
|---|---|
| build | [Hydra](https://github.com/NixOS/hydra) |
| cache | [niks3](https://github.com/Mic92/niks3) |
| CD (pull-mode) | [comin](https://github.com/nlewo/comin) |
| deploy (push-mode) | [deploy-rs](https://github.com/serokell/deploy-rs) |
| secrets | [sops-nix](https://github.com/Mic92/sops-nix) |
| nixpkgs packaging | [nvfetcher](https://github.com/berberman/nvfetcher) |
