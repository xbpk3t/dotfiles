# dotfiles

[![NixOS](https://img.shields.io/badge/NixOS-5277C3?logo=nixos&logoColor=white)](https://nixos.org)
[![flake-check](https://github.com/xbpk3t/dotfiles/actions/workflows/flake-check.yml/badge.svg)](https://github.com/xbpk3t/dotfiles/actions/workflows/flake-check.yml)
[![pre-commit](https://github.com/xbpk3t/dotfiles/actions/workflows/pre-commit.yml/badge.svg)](https://github.com/xbpk3t/dotfiles/actions/workflows/pre-commit.yml)
[![deploy](https://github.com/xbpk3t/dotfiles/actions/workflows/deploy.yml/badge.svg)](https://github.com/xbpk3t/dotfiles/actions/workflows/deploy.yml)

## Fleets

![topology](https://cdn.jsdelivr.net/gh/xbpk3t/dotfiles@topology/topology/latest.svg)

## Stack

### Platform

| Component | Tool |
|---|---|
| Flake | [flake-parts](https://github.com/hercules-ci/flake-parts) + [den](https://github.com/denful/den) |
| NixOS | [NixOS](https://nixos.org) |
| macOS | [nix-darwin](https://github.com/LnL7/nix-darwin) |
| Non-NixOS | [system-manager](https://github.com/numtide/system-manager) |
| Userspace | [home-manager](https://github.com/nix-community/home-manager) |
| Nix installer | [Determinate Nix](https://github.com/DeterminateSystems/determinate) |
| Portable Nix | [nix-portable](https://github.com/davhau/nix-portable) |
| Non-NixOS CM | [Ansible](https://github.com/ansible/ansible) |
| Hardware | [nixos-facter](https://github.com/nix-community/nixos-facter) |
| WSL | [nixos-wsl](https://github.com/nix-community/NixOS-WSL) |
| Android | [nix-android](https://github.com/devindudeman/nix-android) |

### Desktop

| Component | Tool |
|---|---|
| Environment | [GNOME](https://www.gnome.org) |
| Theming | [stylix](https://github.com/nix-community/stylix) |
| Kernel | [chaotic nyx](https://github.com/chaotic-cx/nyx) |

### Network

| Component | Tool |
|---|---|
| Mesh network | [Tailscale](https://github.com/tailscale/tailscale) |
| Proxy | [sing-box](https://github.com/SagerNet/sing-box) + [mihomo](https://github.com/MetaCubeX/mihomo) |

### Delivery

| Component | Tool |
|---|---|
| System deploy | [deploy-rs](https://github.com/serokell/deploy-rs) |
| Secrets | [sops-nix](https://github.com/Mic92/sops-nix) |
| Packaging | [nvfetcher](https://github.com/berberman/nvfetcher) |

### Infra

| Component | Tool |
|---|---|
| IaC | [OpenTofu](https://opentofu.org) + [terranix](https://terranix.org) |
| Monitoring | [Nezha](https://github.com/nezhahq/nezha) |

### Tooling

| Component | Tool |
|---|---|
| Topology | [nix-topology](https://github.com/oddlama/nix-topology) |
| Tests | [nix-unit](https://github.com/nix-community/nix-unit) |
