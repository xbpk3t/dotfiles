#!/usr/bin/env bash
# Emergency fallback: restore a vendor PA's user-level workbench state locally.
#
# Run as root after a container reboot or platform image reset. The nix-portable
# store, HM generation, sops key, and hc wrappers live under the platform user's
# HOME and persist; /nix, the user manager, /etc/passwd shell, and the Nezha
# system unit (optional fallback) may need to be recreated.
#
# The Ansible playbook is the primary path. This script is for the cases where
# SSH/Python is unavailable and Ansible cannot run. It is parameterized by env:
#
#   HM_USER=root HM_HOME=/root HM_UID=0 HM_RUNTIME_DIR=/run/user/0
#   HM_USER_MANAGER=1 HM_INSTALL_PAM=0 HM_SET_SHELL=0 HM_HERDR_LINKS=0
#   HM_NEZHA_SYSTEM=0
#
# Usage: ./restore.sh [generation-path]
#   Default generation: $HM_HOME/.hm-generation
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" >/dev/null 2>&1 && pwd)"

log() { printf '[hm-restore] %s\n' "$*"; }
warn() { printf '[hm-restore] WARN: %s\n' "$*" >&2; }
die() {
  printf '[hm-restore] ERROR: %s\n' "$*" >&2
  exit 1
}

[[ "$(id -u)" -eq 0 ]] || die "run as root (needs /nix, user manager, /etc)"

HM_USER="${HM_USER:-root}"
HM_UID="${HM_UID:-$(id -u "$HM_USER" 2>/dev/null || id -u)}"
HM_HOME="${HM_HOME:-$(getent passwd "$HM_USER" 2>/dev/null | cut -d: -f6 || true)}"
[[ -n "$HM_HOME" ]] || die "cannot resolve home directory for user '$HM_USER'"
HM_RUNTIME_DIR="${HM_RUNTIME_DIR:-/run/user/$HM_UID}"
BIN_DIR="$HM_HOME/.local/bin"
NIX_PORTABLE_BIN="$BIN_DIR/nix-portable"

HM_GEN="${1:-}"
if [[ -z $HM_GEN ]]; then
  [[ -f "$HM_HOME/.hm-generation" ]] || die "no generation given and $HM_HOME/.hm-generation is missing"
  HM_GEN="$(cat "$HM_HOME/.hm-generation")"
fi
[[ -x "$HM_GEN/activate" ]] || die "invalid HM generation: $HM_GEN"

# /nix may be missing or a dangling symlink after an image reset.
if [[ -L /nix && ! -e /nix ]]; then
  rm -f /nix
  ln -s "$HM_HOME/.nix-portable/nix" /nix
  log "recreated /nix -> $HM_HOME/.nix-portable/nix"
elif [[ ! -e /nix ]]; then
  [[ -d "$HM_HOME/.nix-portable/nix" ]] || die "$HM_HOME/.nix-portable/nix is missing"
  ln -s "$HM_HOME/.nix-portable/nix" /nix
  log "created /nix -> $HM_HOME/.nix-portable/nix"
fi

# nix-portable does not put nix-env on PATH; HM activation needs it.
if [[ -x $NIX_PORTABLE_BIN ]]; then
  for c in nix nix-env nix-store nix-build; do
    cat >"$BIN_DIR/$c" <<EOF
#!/usr/bin/env bash
exec $NIX_PORTABLE_BIN $c "\$@"
EOF
    chmod 0755 "$BIN_DIR/$c"
  done
  log "refreshed nix-portable command wrappers"
else
  warn "$NIX_PORTABLE_BIN missing; HM activation may fail"
fi

# herdr-app reaches herdr-core through command -v or ~/.local/bin; the system
# link is only a convenience for non-interactive SSH.
if [[ "${HM_HERDR_LINKS:-0}" == "1" && -d /usr/local/bin && -w /usr/local/bin ]]; then
  for c in hc herdr-core; do
    if [[ -e "$BIN_DIR/$c" ]]; then
      ln -sfn "$BIN_DIR/$c" "/usr/local/bin/$c"
      log "linked /usr/local/bin/$c"
    else
      warn "$BIN_DIR/$c missing"
    fi
  done
fi

# Standard user manager. The HM user services (sops-nix, mihomo, atuin, nezha)
# need it. Do not fight the platform's package manager: install libpam-systemd
# only when explicitly requested, and never abort on apt failure.
if [[ "${HM_USER_MANAGER:-1}" == "1" ]]; then
  if ! compgen -G '/usr/lib/*/security/pam_systemd.so' >/dev/null &&
    [[ ! -e /usr/lib/security/pam_systemd.so ]]; then
    if [[ "${HM_INSTALL_PAM:-0}" == "1" ]]; then
      log "installing libpam-systemd (hm-only system-level change)"
      apt-get update -qq || warn "apt-get update failed; trying install anyway"
      DEBIAN_FRONTEND=noninteractive apt-get install -y libpam-systemd ||
        warn "libpam-systemd install failed; continuing"
    else
      warn "pam_systemd.so missing; user services may not start (HM_INSTALL_PAM=1 to try apt)"
    fi
  fi
  mkdir -p "$HM_RUNTIME_DIR"
  chmod 700 "$HM_RUNTIME_DIR"
  loginctl enable-linger "$HM_USER" 2>/dev/null ||
    warn "could not enable linger for $HM_USER"
  systemctl start "user@$HM_UID.service" 2>/dev/null ||
    warn "could not start user@$HM_UID.service"
  XDG_RUNTIME_DIR="$HM_RUNTIME_DIR" systemctl --user is-system-running 2>/dev/null ||
    warn "systemctl --user is not running"
else
  warn "HM_USER_MANAGER=0; skipping user manager"
fi

# HM activation renders sops secrets, zsh/atuin/gh config, and the Nezha config.
log "activating $HM_GEN"
HOME="$HM_HOME" USER="$HM_USER" XDG_RUNTIME_DIR="$HM_RUNTIME_DIR" PATH="$BIN_DIR:$PATH" \
  "$HM_GEN/activate"

if [[ "${HM_SET_SHELL:-0}" == "1" ]]; then
  usermod -s "$HM_HOME/.nix-profile/bin/zsh" "$HM_USER" 2>/dev/null ||
    warn "could not set $HM_USER shell to zsh"
fi

# Optional system-unit fallback. The default Nezha path is the HM user unit.
# This fallback is root-only (the unit uses /root paths).
if [[ "${HM_NEZHA_SYSTEM:-0}" == "1" ]]; then
  if [[ "$HM_USER" != "root" ]]; then
    warn "HM_NEZHA_SYSTEM=1 is root-only; skipping for $HM_USER"
  elif [[ -f "$SCRIPT_DIR/nezha-agent.service" ]]; then
    install -m 644 "$SCRIPT_DIR/nezha-agent.service" /etc/systemd/system/nezha-agent.service
    systemctl daemon-reload
    systemctl enable --now nezha-agent.service 2>/dev/null ||
      warn "nezha-agent.service did not start yet; check its config"
  else
    warn "nezha-agent.service not found next to restore.sh; skipping"
  fi
fi

log "verification"
"$BIN_DIR/hc" --version 2>/dev/null || warn "hc not found"
"$BIN_DIR/herdr-core" --version 2>/dev/null || warn "herdr-core not found"
getent passwd "$HM_USER"
log "done; verify herdr-app machine list and Nezha dashboard"
