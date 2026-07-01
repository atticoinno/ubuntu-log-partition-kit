#!/usr/bin/env bash
# migrate-var-log.sh — move /var/log onto a dedicated disk on a RUNNING host.
#
#   sudo ./migrate-var-log.sh /dev/nvme1n1
#
# ⚠️  This touches live data. Snapshot/back up first and run in a maintenance
#     window. After it works, backport the fix into your image (cloud-init /
#     Ansible) so you never do this by hand again.
#
# What it does, carefully:
#   1. Refuses to run if /var/log is already a separate mount.
#   2. Refuses to reformat a disk that already has a filesystem (unless FORCE=1).
#   3. Quiets logging, copies logs with rsync, mounts, restores, re-enables.
#   4. Writes a persistent /etc/fstab entry by LABEL.

set -euo pipefail

DEV="${1:-}"
LABEL="varlog"
MOUNT="/var/log"
FORCE="${FORCE:-0}"

die() { echo "ERROR: $*" >&2; exit 1; }

[ "$(id -u)" -eq 0 ] || die "run as root (sudo)."
[ -n "$DEV" ]        || die "usage: $0 /dev/DEVICE"
[ -b "$DEV" ]        || die "$DEV is not a block device."

if mountpoint -q "$MOUNT"; then
  die "$MOUNT is already a separate mount — nothing to do."
fi

if blkid "$DEV" >/dev/null 2>&1 && [ "$FORCE" != "1" ]; then
  die "$DEV already has a filesystem. Re-run with FORCE=1 to overwrite it."
fi

echo ">>> Making ext4 filesystem on $DEV (label=$LABEL)"
mkfs.ext4 -L "$LABEL" ${FORCE:+-F} "$DEV"

echo ">>> Pausing noisy logging services"
systemctl stop rsyslog 2>/dev/null || true
systemctl kill --signal=SIGUSR1 systemd-journald 2>/dev/null || true

STAGE="$(mktemp -d)"
echo ">>> Mounting new volume at staging dir $STAGE"
mount "$DEV" "$STAGE"

echo ">>> Copying existing logs (rsync, preserving attrs)"
rsync -aXS "$MOUNT/" "$STAGE/"

umount "$STAGE"
rmdir "$STAGE"

echo ">>> Registering persistent mount in /etc/fstab"
if ! grep -q "LABEL=$LABEL[[:space:]]" /etc/fstab; then
  echo "LABEL=$LABEL  $MOUNT  ext4  defaults,noatime,nofail  0  2" >> /etc/fstab
fi

echo ">>> Mounting $MOUNT from the new volume"
mount "$MOUNT"

echo ">>> Restarting logging services"
systemctl restart systemd-journald 2>/dev/null || true
systemctl start rsyslog 2>/dev/null || true

echo
echo ">>> Done. Current layout:"
findmnt "$MOUNT"
df -h "$MOUNT"
echo
echo "Verify with: ./ci/check-log-mount.sh"
