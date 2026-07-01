#!/usr/bin/env bash
# check-log-mount.sh — assert /var/log is its own mount, rotation is configured,
# and there's headroom. Exit non-zero on any failure so CI can BLOCK an image
# from being promoted if the substrate isn't set up correctly.
#
# Run against a freshly-booted image in your pipeline:
#   ./ci/check-log-mount.sh
#
# Env overrides:
#   MOUNT=/var/log         mount point to check
#   MAX_USE_PCT=80         fail if the log partition is fuller than this

set -uo pipefail

MOUNT="${MOUNT:-/var/log}"
MAX_USE_PCT="${MAX_USE_PCT:-80}"
fail=0

note() { printf '  %s\n' "$1"; }
ok()   { printf 'PASS %s\n' "$1"; }
bad()  { printf 'FAIL %s\n' "$1"; fail=1; }

# 1. /var/log must be a separate mount, not part of the root filesystem.
if mountpoint -q "$MOUNT"; then
  ok "$MOUNT is a dedicated mount"
  note "$(findmnt -no SOURCE,FSTYPE,SIZE "$MOUNT")"
else
  bad "$MOUNT is NOT a separate mount (it shares the root disk)"
fi

# 2. It must be in fstab so it survives a reboot.
if findmnt -no SOURCE --fstab "$MOUNT" >/dev/null 2>&1; then
  ok "$MOUNT has a persistent /etc/fstab entry"
else
  bad "$MOUNT is not in /etc/fstab — it won't survive a reboot"
fi

# 3. logrotate must be present and have at least one policy.
if command -v logrotate >/dev/null 2>&1 && \
   compgen -G "/etc/logrotate.d/*" >/dev/null; then
  ok "logrotate is installed with at least one policy"
else
  bad "logrotate missing or no policies in /etc/logrotate.d/"
fi

# 4. journald must have a size cap so it can't fill the partition.
if grep -Rqs '^SystemMaxUse=' /etc/systemd/journald.conf /etc/systemd/journald.conf.d/ 2>/dev/null; then
  ok "journald SystemMaxUse is capped"
else
  bad "journald SystemMaxUse is not set — the journal can grow unbounded"
fi

# 5. Headroom check — the partition shouldn't already be near full.
if mountpoint -q "$MOUNT"; then
  use=$(df --output=pcent "$MOUNT" | tail -1 | tr -dc '0-9')
  if [ "${use:-100}" -le "$MAX_USE_PCT" ]; then
    ok "$MOUNT usage ${use}% is within ${MAX_USE_PCT}%"
  else
    bad "$MOUNT usage ${use}% exceeds ${MAX_USE_PCT}%"
  fi
fi

echo
if [ "$fail" -eq 0 ]; then
  echo "All log-partition checks passed."
else
  echo "Log-partition checks FAILED — do not promote this image."
fi
exit "$fail"
