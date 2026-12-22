# Storage Layout

The HomeLab separates desired configuration, service runtime state, and user storage.

## Locations

| Location | Purpose | Managed by Git |
| --- | --- | --- |
| `~/repos/HomeLab` | Desired configuration, documentation, Compose files, Caddyfile, Homepage YAML, scripts. | Yes |
| `${HOMELAB_STATE_DIR}` | Service runtime state, databases, generated config, service logs, PKI material, app metadata. | No |
| `${HOMELAB_STORAGE_DIR}` | User data such as media, photos, documents, and backups. | No |

Defaults:

```env
HOMELAB_STATE_DIR=/homelab/state
HOMELAB_STORAGE_DIR=/homelab/storage
```

These paths are host-specific and are configured through `.env`.

## Expected Tree

```text
/homelab
|-- state
|   |-- authentik
|   |-- caddy
|   |-- immich
|   |-- jellyfin
|   |-- technitium
|   |-- trust
|   |-- uptime-kuma
|   `-- ...
`-- storage
    |-- media
    |   |-- Movies
    |   `-- Series
    |-- immich
    |   `-- data
    |-- users
    |-- documents
    `-- backups
        |-- authentik
        `-- immich
```

## Current Service State

| Service | Runtime state |
| --- | --- |
| Caddy | `${HOMELAB_STATE_DIR}/caddy/data`, `${HOMELAB_STATE_DIR}/caddy/config` |
| Technitium | `${HOMELAB_STATE_DIR}/technitium/config`, `${HOMELAB_STATE_DIR}/technitium/logs` |
| Authentik | `${HOMELAB_STATE_DIR}/authentik/postgresql`, `${HOMELAB_STATE_DIR}/authentik/data` |
| Uptime Kuma | `${HOMELAB_STATE_DIR}/uptime-kuma/data` |
| Jellyfin | `${HOMELAB_STATE_DIR}/jellyfin/config`, `${HOMELAB_STATE_DIR}/jellyfin/cache` |
| Immich | `${HOMELAB_STATE_DIR}/immich/postgresql`, `${HOMELAB_STATE_DIR}/immich/cache`, `${HOMELAB_STATE_DIR}/immich/model-cache` |
| Prowlarr | `${HOMELAB_STATE_DIR}/prowlarr/config` |
| Radarr | `${HOMELAB_STATE_DIR}/radarr/config` |
| Sonarr | `${HOMELAB_STATE_DIR}/sonarr/config` |
| Grafana | `${HOMELAB_STATE_DIR}/grafana/data` |
| [Shared container CA trust](tls.md#container-ca-trust) | `${HOMELAB_STATE_DIR}/trust/caddy-root.crt` (public CA certificate only) |
| Prometheus | `${HOMELAB_STATE_DIR}/prometheus/data` |
| Homepage | Git-managed YAML in `applications/homepage/config/` |
| Glances | Git-managed config in `applications/glances/config/glances.conf` |
| OpenSpeedTest | No persistent state |

Homepage, Glances, Prometheus, and Grafana provisioning keep static configuration in Git because those files describe desired configuration, not runtime state. Grafana dashboards created in the UI live in Grafana runtime state unless they are exported and committed under `applications/monitoring/config/grafana/dashboards/`.

## Immich Layout

[Immich](../applications/immich/README.md) uses two bind mounts under `${HOMELAB_STORAGE_DIR}`.

| ZFS dataset | Host directory relative to the storage root | Container path | Contents |
| --- | --- | --- | --- |
| `tank/immich` | `immich/data` | `/data` | Originals, profiles, thumbnails and encoded videos |
| `tank/backups` | `backups/immich` | `/data/backups` | Immich PostgreSQL dumps |

The nested mount limits access to Immich's own dumps. A snapshot of
`tank/immich` excludes the dumps. Both datasets share the same pool.

## ZFS startup checks

Verify the mounted dataset before creating library directories or starting
services. `create_host_path: false` rejects missing directories, but an
existing directory on the system disk can still satisfy that check.

## Jellyfin Layout

Jellyfin uses this layout:

```yaml
volumes:
  - ${HOMELAB_STATE_DIR:-/homelab/state}/jellyfin/config:/config
  - ${HOMELAB_STATE_DIR:-/homelab/state}/jellyfin/cache:/cache
  - ${HOMELAB_STORAGE_DIR:-/homelab/storage}/media:/media:ro
```

## Media Management Layout

Radarr mounts `${HOMELAB_STORAGE_DIR}/media/Movies` read-write at `/data/media/Movies`; Sonarr mounts `${HOMELAB_STORAGE_DIR}/media/Series` read-write at `/data/media/Series`. Prowlarr mounts no user storage. Each application can access only its own collection.

Set `HOMELAB_STORAGE_DIR` to the absolute storage root and grant the configured
`HOMELAB_UID` and `HOMELAB_GID` access to the relevant libraries.

See [Media Management Setup](media-management.md) for directory permissions and library configuration.

## Rationale

Service state is separated from Git so the repository stays clean, reproducible, and safe to share.

User data is separated from service state because media, photos, documents, and backups have different backup and storage needs than application databases or generated config.

Keep service state on fast SSD storage where practical. The configured
storage root provides stable paths for the ZFS datasets mounted below it.
Use the configured HomeLab layout instead of `/srv` or `/var/lib/homelab`.
