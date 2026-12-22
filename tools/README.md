# HomeLab Tools

## Authentik Backup

`backup-authentik.sh` backs up PostgreSQL with `pg_dump`, uploaded data, and the
authentik secrets. It briefly stops server and worker to keep those components
consistent, then restarts them. Its default destination is
`${HOMELAB_STORAGE_DIR}/backups/authentik`. See the
[Authentik backup and recovery guide](../infrastructure/authentik/README.md#backup-and-restore).

## State Backup

`backup-state.sh` creates a compressed, timestamped archive of
`${HOMELAB_STATE_DIR}`. Use it for manual backups of the stopped stack before maintenance.

The script reads `HOMELAB_STATE_DIR` from the repository `.env` file when it is
available and otherwise uses `/homelab/state`.

### Requirements

- Run the commands from the repository root on the Ubuntu HomeLab server.
- Ensure `tar`, `gzip`, and `sha256sum` are available. They are included in a
  normal Ubuntu Server installation.
- Use a private destination outside the repository and `${HOMELAB_STATE_DIR}`.
  The archive contains databases and private keys. The script sets `umask 077`.
  On filesystems without Unix permissions, restrict access at the mount.
- Run with enough permissions to read every service's state files. This will
  normally require `sudo`.

### Create A Consistent Backup

Before maintenance that affects Immich, verify a recent
[Immich database dump](../applications/immich/README.md#backup-and-recovery)
while the application is running. The state archive excludes Immich.

Stop the Compose services so the included databases stay consistent during
archiving. Run this Bash block from the repository root on the Ubuntu server.
Replace `/path/to/backup-folder` with the backup destination.

```bash
(
  set -e
  docker compose stop
  backup_status=0
  sudo ./tools/backup-state.sh /path/to/backup-folder || backup_status=$?
  docker compose start
  exit "$backup_status"
)
```

If the stop fails, the block skips the backup. Check `docker compose ps -a`
for partially stopped services. After a successful stop, the block attempts
to restart services even if archiving fails and returns a nonzero status
if either operation fails.

The script displays transferred bytes, rate, and elapsed time when `pv` is
installed. Otherwise, it uses GNU `dd` progress output, which is available on
Ubuntu. A successful run creates an archive and checksum such as:

```text
/path/to/backup-folder/homelab-state-20261004-130730.tar.gz
/path/to/backup-folder/homelab-state-20261004-130730.tar.gz.sha256
```

Each run creates a new timestamped archive. Existing backups are not changed or
automatically removed. Unix ownership, permissions, links, ACLs, and extended
attributes are stored inside the archive, so the destination filesystem does
not need to support them. This makes the format suitable for destinations such
as exFAT-formatted external disks.

### Included Data

The backup contains the service state under `${HOMELAB_STATE_DIR}`, including
Technitium configuration, Caddy state and internal PKI, Uptime Kuma data,
Jellyfin configuration, Prowlarr/Radarr/Sonarr configuration and databases, and Grafana state.

The archive excludes two directories under `${HOMELAB_STATE_DIR}`.

- `immich/` includes the PostgreSQL cluster and caches. Immich manages
  its own database dumps. The media and dumps live outside the state tree.
- `prometheus/data/` contains historical metrics. A fresh restore starts
  with empty metrics history.

### Interrupted Backups

The script first writes a hidden archive whose name ends in `.partial`. It
removes that marker only after archive creation and checksum generation succeed.
A remaining `.partial` file is incomplete and must not be used as a known-good
backup.

If the block was interrupted or the restart failed, check the service state
and restart stopped services from the repository root on the Ubuntu server.

```bash
docker compose start
```

### Restore

Use the same database major versions as the backup. On the Ubuntu server,
verify the checksum in the archive directory. Set `ARCHIVE` to the absolute
path of the trusted archive and keep the checksum file beside it.

```bash
sudo sh -c 'cd "$(dirname -- "$1")" && sha256sum --check "$(basename -- "$1").sha256"' sh "${ARCHIVE:?}"
```

After successful verification, work from the repository root. Stop all services
with `docker compose stop` if containers exist. Preserve the old state separately
and prepare a new, empty state location. Extracting over an existing PostgreSQL
cluster can leave files from a different point in time.

Run the following in Bash with the server's private `.env` in place. The
directory creation fails if the destination already exists. For a dedicated
state mount, use an empty subdirectory on that mount as `HOMELAB_STATE_DIR`.

```bash
(
  set -e
  . ./.env
  state="${HOMELAB_STATE_DIR:-/homelab/state}"
  sudo mkdir -m 0700 -- "$state"
  sudo tar --extract --gzip --numeric-owner --same-owner --acls --xattrs \
    --file="${ARCHIVE:?}" --directory="$state"
)
```

Stop on any error. Verify the [ZFS mounts](../docs/storage-layout.md#zfs-startup-checks)
and directory ownership. Start only the [infrastructure services](../README.md#quick-start-on-the-server)
with the restored state and verify DNS and Authentik access.

The restored state directory has no `immich/` subtree. If the original
Immich installation is intact, put its existing `immich/` directory back under
`${HOMELAB_STATE_DIR}` while Immich is stopped and keep its media in place.
Otherwise, [restore Immich from a native dump](../applications/immich/README.md#restore-a-database-dump)
and matching media before starting the full stack. Run `docker compose up -d`
from the repository root and verify application access.

The archive retains Unix metadata even when it is stored on a filesystem that
cannot represent that metadata directly.

### Recovery Boundary

Keep a copy of the archive on independent storage. A failure of the disk
holding both the state directory and its backup can destroy both copies.
