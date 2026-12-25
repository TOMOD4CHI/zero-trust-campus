#!/usr/bin/env bash
# Encrypted storage for campus data, and the posture agent.
#   sudo ./campus.sh create                       once: makes ~/campus.img (2 GB), asks for a passphrase
#   sudo ./campus.sh install ADMIN-PC-01 ~/campus-ca   once: copies the certificate in, starts the agent
#   sudo ./campus.sh unlock | lock                each day
#        ./campus.sh browse                       campus browser, its files stay in the storage
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")"
MNT=/mnt/campus
die() { echo "error: $*" >&2; exit 1; }
as_root() { [ "$(id -u)" = 0 ] && [ -n "${SUDO_USER:-}" ] || die "run this with sudo, from your own account"; }
image() { echo "$(getent passwd "$SUDO_USER" | cut -d: -f6)/campus.img"; }
unlocked() { mountpoint -q "$MNT"; }

open_storage() {
  [ -e /dev/mapper/campus ] || cryptsetup open --type luks "$(image)" campus
  mkdir -p "$MNT"
  mount -o nosuid,nodev /dev/mapper/campus "$MNT"
}

case "${1:-}" in
create)
  as_root; IMG=$(image)
  [ ! -e "$IMG" ] || die "$IMG already exists, nothing was changed"
  command -v cryptsetup >/dev/null || die "install it first: sudo apt install cryptsetup-bin"
  trap 'rm -f "$IMG"; echo "creation failed, $IMG removed" >&2' ERR
  (umask 077; fallocate -l "${SIZE:-2G}" "$IMG")
  cryptsetup luksFormat --type luks2 --batch-mode --verify-passphrase "$IMG"
  echo "Same passphrase again, to open it:"
  cryptsetup open --type luks "$IMG" campus
  trap - ERR
  mkfs.ext4 -q -L campus /dev/mapper/campus
  open_storage
  chown "$SUDO_USER:" "$IMG" "$MNT"; chmod 700 "$MNT"
  echo "Ready: $MNT" ;;
unlock)
  as_root
  unlocked && die "already unlocked"
  open_storage
  systemctl try-restart campus-agent 2>/dev/null || true      # reports at once
  echo "Unlocked: $MNT" ;;
lock)
  as_root
  unlocked || die "already locked"
  umount "$MNT" || die "still in use, close the campus browser and its files first"
  cryptsetup close campus
  echo "Locked" ;;
install)
  as_root; NAME=${2:-}; FROM=${3:-}
  [ -n "$FROM" ] || die "usage: sudo ./campus.sh install ADMIN-PC-01 FOLDER_WITH_CERTIFICATES"
  unlocked || die "unlock the storage first"
  for f in "$NAME.crt" "$NAME.key" ca.crt; do [ -f "$FROM/$f" ] || die "missing: $FROM/$f"; done
  openssl verify -CAfile "$FROM/ca.crt" "$FROM/$NAME.crt" >/dev/null || die "certificate not signed by this CA"
  install -d -m 700 "$MNT/device"
  install -m 600 "$FROM/$NAME.crt" "$MNT/device/device.crt"
  install -m 600 "$FROM/$NAME.key" "$MNT/device/device.key"
  install -m 600 "$FROM/ca.crt" "$MNT/device/ca.crt"
  id campus-agent >/dev/null 2>&1 || useradd --system --no-create-home --shell /usr/sbin/nologin campus-agent
  install -D -m 644 agent.py /opt/campus-agent/agent.py
  install -m 644 campus-agent.service /etc/systemd/system/campus-agent.service
  systemctl daemon-reload
  systemctl enable campus-agent
  systemctl restart campus-agent
  echo "Agent started for $NAME. Follow it with: journalctl -fu campus-agent" ;;
browse)
  [ "$(id -u)" != 0 ] || die "without sudo"
  unlocked || die "unlock the storage first"
  # HOME too: Brave and Chrome keep certificates in ~/.local/share/pki, outside their profile folder
  mkdir -p "$MNT/home/Downloads"
  for b in brave-browser google-chrome chromium; do
    command -v "$b" >/dev/null && HOME="$MNT/home" exec "$b" --user-data-dir="$MNT/home/browser" "${@:2}"
  done
  die "no Brave, Chrome or Chromium found" ;;
*) sed -n '2,6s/^# \{0,1\}//p' "$0"; exit 1 ;;
esac
