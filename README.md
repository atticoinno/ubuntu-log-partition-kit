# ubuntu-log-partition-kit

Drop-in files to give Ubuntu servers a **dedicated `/var/log` partition** with **log rotation** — codified so every host in your fleet inherits it, verified in CI, and sized for capacity planning.

> Companion to the article *"Taming the Behemoth: Why a Linux Grandmaster Gives Logs Their Own Partition."*
> The point: don't hand-carve a partition on one box. Encode it once, propagate to the fleet, test it in your pipeline.

---

## What's in here

```
.
├── terraform/          # attach a dedicated log disk (AWS EBS example)
│   └── main.tf
├── cloud-init/         # format + mount /var/log on first boot
│   └── log-volume.yaml
├── ansible/            # do it on already-running hosts
│   └── log-partition.yml
├── logrotate/          # per-app rotation policy
│   └── myapp
├── systemd/            # cap the journald journal
│   └── journald-size.conf
├── ci/                 # assert /var/log is a real separate mount
│   └── check-log-mount.sh
└── scripts/            # careful migration for existing servers
    └── migrate-var-log.sh
```

Pick the layer that matches how you provision:

| You provision with… | Use |
|---|---|
| Golden images / first boot | `cloud-init/log-volume.yaml` |
| Terraform + cloud | `terraform/main.tf` (disk) + cloud-init (mount) |
| Config management on live hosts | `ansible/log-partition.yml` |
| An already-running server, by hand | `scripts/migrate-var-log.sh` |

Rotation (`logrotate/`, `systemd/`) applies in **all** cases.

---

## Quick start

### New hosts (cloud-init)

Attach a second disk (see `terraform/main.tf`), then pass `cloud-init/log-volume.yaml` as user-data. On first boot it formats the disk, mounts it at `/var/log`, preserves existing logs, and writes a persistent `/etc/fstab` entry.

### Existing hosts (Ansible)

```bash
ansible-playbook -i inventory ansible/log-partition.yml \
  -e log_device=/dev/nvme1n1 -e log_size_gb=20
```

### Existing single host (manual, careful)

```bash
sudo ./scripts/migrate-var-log.sh /dev/nvme1n1
```

### Rotation (everywhere)

```bash
sudo cp logrotate/myapp        /etc/logrotate.d/myapp
sudo cp systemd/journald-size.conf /etc/systemd/journald.conf.d/00-size.conf
sudo systemctl restart systemd-journald
sudo logrotate --debug /etc/logrotate.conf   # dry-run, verify
```

### Verify (run in CI)

```bash
./ci/check-log-mount.sh   # exits non-zero if /var/log is NOT its own mount
```

---

## Sizing rules of thumb

| Workload | `/var/log` size |
|---|---|
| Small app / low traffic | 5–10 GB |
| Busy web / API / CI runner | 20–50 GB |
| Database / high-volume logging | 50 GB+ |

Worst-case footprint is computable: `daily log volume × retention days × compression ratio`. Set retention in `logrotate/myapp`, size the disk above the ceiling, alert at ~80%.

---

## Notes

- Examples target **Ubuntu 22.04/24.04** and `ext4`. Adjust device names (`/dev/nvme1n1`, `/dev/sdb`, …) to your platform — they vary by cloud and instance type.
- Everything here is intentionally small and readable. Fork it, wire it into your own image pipeline, and make "`/var/log` is a separate mount" an invariant your CI enforces before promoting an image.
- MIT licensed — see `LICENSE`.
