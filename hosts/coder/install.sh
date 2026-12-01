#!/usr/bin/env bash
set -euo pipefail

# --- Configuration ---
REPO_URL="https://github.com/JohannesNakayama/dotfiles.git"
DOTFILES_DIR="$HOME/dotfiles"
NIX_PERSIST_DIR="$HOME/.local/share/nix"
HM_CONFIG="coder"

PROXY_VARS="http_proxy,https_proxy,no_proxy,HTTP_PROXY,HTTPS_PROXY,NO_PROXY,SSL_CERT_FILE,NIX_SSL_CERT_FILE"

echo "==> [1/6] Setting up persistent /nix bind-mount..."
mkdir -p "$NIX_PERSIST_DIR"
sudo chown root:root "$NIX_PERSIST_DIR"
sudo chmod 755 "$NIX_PERSIST_DIR"

if ! mountpoint -q /nix; then
  sudo mkdir -p /nix
  sudo mount --bind "$NIX_PERSIST_DIR" /nix
fi

echo "==> [2/6] Installing Nix via NixOS/nix-installer (if not already installed)..."
if [ ! -x /nix/var/nix/profiles/default/bin/nix ]; then
  curl --proto '=https' --tlsv1.2 -sSf -L https://channels.nixos.org/nix-latest/nix-installer | \
    sudo --preserve-env="$PROXY_VARS" sh -s -- install linux \
      --init none \
      --no-confirm
else
  echo "    Nix is already installed in $NIX_PERSIST_DIR, skipping installer."
fi

echo "==> [3/6] Starting nix-daemon..."
if [ -x /nix/var/nix/profiles/default/bin/nix-daemon ] && ! pgrep -x nix-daemon > /dev/null; then
  sudo --preserve-env="$PROXY_VARS" \
    /nix/var/nix/profiles/default/bin/nix-daemon >/tmp/nix-daemon.log 2>&1 &
  for _ in $(seq 1 30); do
    [ -S /nix/var/nix/daemon-socket/socket ] && break
    sleep 0.1
  done
fi

# Load Nix into current script environment
if [ -e '/nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh' ]; then
  # shellcheck disable=SC1091
  . '/nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh'
fi
export NIX_REMOTE=daemon

echo "==> [4/6] Persisting user-level flake config..."
mkdir -p "$HOME/.config/nix"
if ! grep -q "experimental-features" "$HOME/.config/nix/nix.conf" 2>/dev/null; then
  echo "experimental-features = nix-command flakes" >> "$HOME/.config/nix/nix.conf"
fi

echo "==> [5/6] Cloning or updating dotfiles repository..."
if [ ! -d "$DOTFILES_DIR/.git" ]; then
  git clone "$REPO_URL" "$DOTFILES_DIR"
else
  git -C "$DOTFILES_DIR" pull --ff-only
fi

echo "==> [6/6] Activating Home Manager configuration (#$HM_CONFIG)..."
# Remove pre-seeded nix.conf if Home Manager manages it cleanly, or let -b backup handle it
nix run home-manager/master -- switch --flake "$DOTFILES_DIR#$HM_CONFIG" -b backup

echo "==> Done! Start a new shell with: exec zsh"
