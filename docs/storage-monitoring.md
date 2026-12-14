# Storage Monitoring

## Architecture

Storage is managed by the Ubuntu host. Docker monitoring observes it through
unmodified smartctl-exporter v0.15.0, node-exporter, and zfs-exporter v2.5.2; Prometheus stores metrics
and Grafana provisions Storage Overview (UID `homelab-storage`).

Collection is managed by Docker Compose. Prometheus recording rules provide
drive grouping, identity mapping, and derived metrics.

## Configuration

Maintain these files directly in Git:

- `applications/monitoring/compose.yaml`: exporter access and service configuration.
- `applications/monitoring/config/prometheus/storage-recording-rules.json`:
  discovery/grouping, expected drive counts, native-exporter identity joins, physical disk I/O, and
  Seagate command-timeout calculations.
- `applications/monitoring/config/grafana/dashboards/storage-overview.json`:
  dashboard queries and layout.
- `applications/monitoring/config/grafana/provisioning/alerting/storage.json`:
  eight storage alerts and provisioning cleanup entries.

Internal NVMe namespaces and HDDs on the DAS connection are discovered from
`node_disk_info`. The DAS selector uses
`pci-0000:00:0d[.]0-usb-0:3[.][1-4]:.*`, covering the four downstream ports of
the enclosure's USB connection. Moving the enclosure to a different host port
requires rechecking this selector; it identifies a connection location, not an
enclosure serial. Standalone USB disks on other connections are excluded.

Expected counts are four DAS HDDs and at least one internal NVMe namespace.
A low-count alert cannot name a disconnected drive or detect an unexpected
replacement that preserves the count. Disconnected drives disappear from the
discovered Drive filter. Disk replacements require no serial-list edits.

`storage_drive_info` records the runtime serial, WWN, kind, and group from
node-exporter. SMART mappings join the exporter-reported serial to that discovered
inventory and require the OS identity to be present. Hardware serials and WWNs
are visible in local metrics and Grafana but are not stored in repository files.
Mappings assume the current single-NUC deployment.

The `storage_disk_os_*` recording rules label I/O metrics with physical drive
identity. SMART panels query native metrics through the inventory mapping.
Recording-rule history is available from the time each rule starts evaluating;
rules do not backfill the TSDB.

## Coverage And Limitations

The dashboard covers exporter availability, cached SMART inventory, discovered drive counts,
SMART health, temperatures, ATA sector/error attributes, NVMe health/wear/spare,
disk and DAS I/O, filesystems, supported lifetime counters, native ZFS pool state,
potentially cached pool/dataset properties, host-wide ARC, and logical dataset I/O.

Physical-read age/freshness, sleeping/unreadable states, detailed self-test
status/results/age, kernel transport counters, and journal-reader status are
outside this dashboard's coverage. The exporter does not supply these reliably.

A successful scrape may return cached SMART values after physical reads fail.
The cached exit-status metric does not close that gap. SMART health and
temperature panels show the last accepted reading, not guaranteed fresh data.
Drive counts are withheld when node-exporter is unavailable; a missing disk
is not inferred solely from missing SMART readings. Missing SMART snapshots
show Unavailable rather than a passing or zero value.

HDD warning/critical temperature thresholds are 45/50 C, not NVMe thresholds.
ATA pending sectors are gauges; new-error estimates apply only to suitable
event totals and available observed history. Seagate attribute 188 is split
into three 16-bit fields using PromQL. Attribute 200 is a pressure-limit
attribute, not a helium percentage. HDD lifetime LBAs use logical sector size.
Latency panels omit intervals without corresponding I/O operations rather than
displaying a fabricated zero.

Notification delivery is still deferred. Host smartd runs independently;
scheduled SMART tests and ZFS maintenance are separate host-administration work.
Monitoring does not start, abort, or schedule tests.

## ZFS Metrics

### Deployment And Privileges

[pdf/zfs_exporter v2.5.2](https://github.com/pdf/zfs_exporter/releases/tag/v2.5.2)
(released 2026-11-15) was the latest stable release verified on 2026-12-14.
The official image is `ghcr.io/pdf/zfs_exporter`; Compose pins the full release
tag `v2.5.2`. The image supports `linux/amd64` and `linux/arm64`, with Docker
selecting the host architecture.

The service stays internal on `proxy` at `zfs-exporter:9134`, without a host port
or Caddy route, and uses `restart: unless-stopped`. Prometheus scrapes every
15 seconds with a 10-second timeout; the exporter collection deadline is 8 seconds.
Only `tank` pool and filesystem properties are selected. Snapshot and volume
collectors are disabled because this pool currently contains only filesystems.
ARC and dataset I/O remain with node-exporter; physical SMART health remains
with smartctl-exporter. Storage Overview uses these properties; recording rules
and alerts remain unchanged.

The container follows the [upstream Docker deployment](https://github.com/pdf/zfs_exporter/blob/v2.5.2/README.md#docker):

- `/:/host:ro,rslave` supplies host ZFS binaries, libraries, and host filesystem
  visibility. Slave propagation carries host unmounts into the container so it
  does not retain mounts that prevent dataset destruction. It does not propagate
  container mount changes back to the host.
- `/dev/zfs:/dev/zfs:rw` permits ZFS control-device access without granting
  device creation or mapping individual DAS block devices.
- All capabilities are dropped except `SYS_CHROOT`, `SETUID`, and `SETGID`.
  The exporter process runs as root to enter the chroot and drop credentials;
  the host `zpool` and `zfs` commands run as `65534:65534` with no supplementary
  groups. No host ZFS delegation or permissions were changed.
- The container filesystem is read-only and `no-new-privileges` is enabled.
  It uses neither privileged mode, host networking, host PID visibility, nor
  the Docker socket. Read-only mounts do not make device ioctls read-only;
  this remains trusted host-observation software.

The image contains only the exporter and invokes the host's own tools using its
`--host-root=/host` entrypoint. Deployment logs confirmed matching OpenZFS userland
and kernel versions `2.4.1-1ubuntu5.1`.

The repository, `/var/lib/docker`, and monitoring state reside on the host's
ext4 NVMe root filesystem. No monitoring service depends on `tank` or on this
exporter's health, and no new persistent state is needed. DAS loss can impair
ZFS queries without making Prometheus or Grafana depend on a DAS mount.
Physical failure behavior has not been tested; container separation cannot
guarantee immunity from host kernel or device-driver stalls.

### Actual Metric Coverage

The running `/metrics` endpoint and Prometheus queries were inspected on
2026-12-14. The table lists every enabled pool and dataset metric, rather than
assuming all upstream properties are collected.

| Category | Actual metric names | Coverage and limitations |
| --- | --- | --- |
| Pool health and availability | `zfs_pool_health`; existing `node_zfs_zpool_state` | Exporter codes: 0 ONLINE, 1 DEGRADED, 2 FAULTED, 3 OFFLINE, 4 UNAVAIL, 5 REMOVED, 6 SUSPENDED. Node state uses a `state` label and one-hot values. Neither cached exporter health nor HTTP `up` proves current pool availability. There is no dedicated pool-present/freshness metric. |
| Pool capacity, allocation, fragmentation | `zfs_pool_size_bytes`, `zfs_pool_allocated_bytes`, `zfs_pool_free_bytes`, `zfs_pool_capacity_ratio`, `zfs_pool_fragmentation_ratio` | Ratios are fractions of 1, converted from ZFS percentages and retaining their precision limits. Pool size/free are raw pool accounting, not RAIDZ2 filesystem-usable space; use dataset availability for usable capacity. |
| Dataset capacity and usage | `zfs_dataset_available_bytes`, `zfs_dataset_logical_used_bytes`, `zfs_dataset_quota_bytes`, `zfs_dataset_referenced_bytes`, `zfs_dataset_used_bytes`, `zfs_dataset_used_by_dataset_bytes`, `zfs_dataset_written_bytes` | Filesystem properties with `name`, `pool`, and `type` labels. Quota 0 means no quota. Parent usage can include descendants; summing all datasets double-counts space. `written_bytes` is a gauge since the previous snapshot, not an I/O counter. Snapshot/zvol metrics are not enabled. |
| Dataset compression ratio | `zfs_dataset_compression_ratio` | Explicitly enabled. Upstream emits compressed/uncompressed, the reciprocal of the ZFS CLI multiplier: CLI 2.00x becomes 0.5. All current datasets report 1. |
| Encryption key status | `zfs_dataset_keystatus` | Explicitly enabled: 0 none/not applicable, 1 available, 2 unavailable. All eight filesystem datasets currently report 1. This describes key loading, not encryption algorithm or key material. |
| Vdev and disk health | None from zfs-exporter | No vdev topology or per-vdev/per-disk ZFS state. Existing `smartctl_device_smart_status` supplies physical SMART assessment, which is not ZFS vdev health. |
| READ, WRITE, CKSUM errors | None | ZFS pool/vdev/disk error counts from `zpool status` are unsupported. SMART errors and ARC/L2ARC statistics are not substitutes. |
| Permanent data errors | None | No permanent error count or damaged-file list. |
| Scrub status, progress, results | None | No running/completed scrub state, percentage, byte progress, repaired bytes, errors, or last-scrub timestamps. |
| Pool I/O statistics | None from zfs-exporter; existing `node_zfs_zpool_dataset_nread`, `node_zfs_zpool_dataset_nwritten`, `node_zfs_zpool_dataset_reads`, `node_zfs_zpool_dataset_writes` | Native node metrics supply per-dataset byte/operation counts. They are not pool/vdev `zpool iostat` statistics. No pool/vdev throughput, latency, or queue metrics are supplied by this exporter. |

Exporter diagnostics present in both the endpoint and Prometheus:

```text
zfs_exporter_build_info
zfs_scrape_collector_duration_seconds
zfs_scrape_collector_success
```

Both collector diagnostics carry `collector="pool"` or
`collector="dataset-filesystem"` during normal collection. Standard `go_*`,
`process_*`, and `promhttp_*` exporter instrumentation is also exposed;
Prometheus supplies `up` and `scrape_*` metrics itself.

There are 18 `zfs_*` metric families and 83 series: six pool samples, nine
properties for each of eight filesystems, four collector diagnostic samples,
and one build sample. Filesystems observed:

```text
tank
tank/backups
tank/downloads
tank/immich
tank/media
tank/shared
tank/users
tank/users/vinser52
```

The [pool collector](https://github.com/pdf/zfs_exporter/blob/v2.5.2/collector/pool.go)
and [dataset collector](https://github.com/pdf/zfs_exporter/blob/v2.5.2/collector/dataset.go)
only query selected `zpool get` / `zfs get` properties. They do not parse
`zpool status` or `zpool iostat`. Compression and status encodings come from
[transform.go](https://github.com/pdf/zfs_exporter/blob/v2.5.2/collector/transform.go).
No workarounds for missing metrics are deployed.

### Unavailable Pools, Caching, And Freshness

The following is source review, not an induced DAS failure test. See
[collector/zfs.go](https://github.com/pdf/zfs_exporter/blob/v2.5.2/collector/zfs.go),
[collector/cache.go](https://github.com/pdf/zfs_exporter/blob/v2.5.2/collector/cache.go),
and [zfs/hostroot_linux.go](https://github.com/pdf/zfs_exporter/blob/v2.5.2/zfs/hostroot_linux.go).

- Each collection first lists pools. If `tank` is absent from a successful
  listing, it logs `Pool unavailable` and collects an empty pool list. Pool and
  dataset samples disappear when that collection replaces the cache, but
  collector success can still be 1 because an empty collection has no error.
  Prometheus `up` can remain 1. Missing is not equivalent to ONLINE or zero errors.
- If pool listing or a property query fails and returns, affected collector
  success becomes 0. Once the collection completes, its cache replaces the old
  cache, removing old samples it did not produce. Other collectors can still
  return valid samples; failures do not necessarily remove all data.
- If collection exceeds 8 seconds, available fresh samples are sent alongside
  older cached samples for metrics not yet collected. The background work
  continues. While that run is outstanding, later scrapes return the cache
  immediately; new collections are not started concurrently.
- The deadline limits HTTP collection waiting, not the underlying ZFS commands:
  commands use `exec.Cmd` without cancellation. If a command blocks indefinitely,
  cache contents can be returned indefinitely. A restart loses the in-memory
  cache; initial blocked collection may therefore expose no ZFS samples.
- There is no cache TTL, age, last-success timestamp, or stale-data flag.
  Cached metrics contain no explicit observation timestamp, so Prometheus stores
  them with new scrape timestamps. `timestamp(...)` or `up == 1` cannot establish
  when the underlying property was read. Late completion publishes success 0
  for exceeding the deadline, but a still-blocked run may retain earlier success.
- v2.5.2 caches collector diagnostic samples by metric name without the collector
  label, so the last collector overwrites the other collector's cached success
  and duration. Both label sets are seen on normal scrapes; cache-only responses
  can contain just one. These diagnostics are not a complete freshness contract.
- Startup resolves host tools and lists pools before serving HTTP. A returned
  error exits the exporter and Compose restarts it; a blocked startup can prevent
  its HTTP endpoint from opening. Other monitoring services have no dependency
  on this startup succeeding.

### Storage Overview ZFS Panels

The existing `homelab-storage` dashboard adds four rows after the original panels:

| Row | Panels |
| --- | --- |
| ZFS Pool Overview | Availability/freshness note; native pool state; expected pool presence; exporter and collector status; raw size/allocated/free; raw utilization; fragmentation. |
| ZFS Dataset Overview | A per-filesystem table of used, available, referenced, logical used, conventional compression multiplier, and reported key status; native filesystem mount observations. |
| ZFS ARC (Host-wide) | Current size, adaptive target, minimum and maximum; data and metadata bytes; overall/demand-data/demand-metadata hit ratios; hits and misses per second; signed ARC and host memory headroom; reclaim/throttle event rates. |
| ZFS Dataset Performance (Logical I/O) | Per-dataset read/write bytes per second and operations per second. No physical-disk or DAS aggregation. |

The hidden `ZFS pool (expected)` variable is the constant `tank`, so a missing pool cannot
silently disappear from a discovery dropdown. The independent `ZFS dataset`
selector filters dataset properties, mount observations, and logical I/O. Existing
Storage group, Drive, and Filesystem selectors keep their original scope; ARC is
host-wide and never filtered by dataset. The original 47 panels, positions, and
queries remain unchanged. No new recording rules or exporters are needed.

Native state and presence require node-exporter HTTP availability and successful
native ZFS collection. A successfully collected missing `tank` is explicitly
`Expected pool absent`; missing/failed collection is `Unavailable`. Native ONLINE
is the kernel's current reported state, not a physical read test or proof of
uninterrupted I/O. Exporter properties are withheld unless native state is ONLINE,
exporter HTTP is reachable, and both enabled property collectors report success.
These are exclusion checks, not a freshness proof: property panels remain labeled
`Potentially Cached`, with neutral colors. Reported key loading and collector
success are never rendered as confirmed healthy. A missing cached collector label
remains Unavailable rather than being replaced by another collector's success.
Current status panels use instant queries and do not reduce a history window to
its last non-null healthy result. Time-series panels preserve gaps.

Raw pool size/free includes RAIDZ2 parity and overhead; it is separate from
per-dataset usable availability. Utilization divides raw allocated bytes by raw
size, avoiding rounding in the exporter's integer-percent capacity property.
Dataset availability is shared pool space and is never summed. Parent `used` and
`logical used` include descendants and are also never summed across the tree.
The dataset table disables totals. The exporter compression ratio is inverted
(`1 / ratio`) and displayed as `x`; nonpositive/missing values remain unavailable.
All byte gauges use Grafana byte units; percentages use fraction-of-one units.

Mount observation joins native ZFS filesystem `device` labels to dataset `name`.
A matching `node_filesystem_device_error == 0`, native ONLINE pool, and successful
filesystem/ZFS collectors indicate `Mounted; statfs OK`. A filesystem read error
is explicit; missing samples remain unavailable rather than assumed mounted or
unmounted. Both `tank` and `tank/users` have `canmount=off`, verified read-only;
no filesystem samples are expected for these parents. Mount observations cannot
prove ongoing data reads or writes.

ARC `size`, `c`, `c_min`, `c_max`, data/metadata sizes, and memory headroom are
gauges. The live maximum is 34,359,738,368 bytes (32 GiB); this is displayed without
changing the limit. Current size can be below the minimum target. ARC estimated
headroom is signed and may go negative, so its graph is not clipped at zero.
Host `MemAvailable` is a separate estimate, not added to ARC headroom.

Node-exporter v1.9.1 exposes ARC and objset kstats as Prometheus `untyped`, although
OpenZFS hits/misses, reclaim/throttle events, and dataset byte/operation totals are
cumulative counters. Only these cumulative values use `rate()` with
`$__rate_interval` for reset handling. Overall and demand hit ratios divide the
hit rate by hit-plus-miss rate; zero-denominator intervals are undefined and leave
gaps. Demand-data has no accesses in the acceptance window, so its empty ratio
is expected. Dataset I/O also requires the current raw series to be present,
preventing an old range-vector rate from continuing after that dataset vanishes.
No unknown intervals are zero-filled. See the upstream
[node-exporter implementation](https://github.com/prometheus/node_exporter/blob/v1.9.1/collector/zfs_linux.go),
[OpenZFS dataset counters](https://github.com/openzfs/zfs/blob/zfs-2.4.1/module/zfs/dataset_kstats.c),
and [ARC implementation](https://github.com/openzfs/zfs/blob/zfs-2.4.1/module/zfs/arc.c).

The existing coverage gaps remain: vdev health, ZFS READ/WRITE/CKSUM errors,
permanent data errors, and scrub/resilver state, progress, and results. Neither
SMART nor logical dataset I/O is presented as a substitute.

Dashboard acceptance on 2026-12-14:

- All 90 panel expressions (52 existing and 38 new) were evaluated against live
  Prometheus; every expression succeeded without warnings. All 51 time-series
  target expressions were also evaluated over 30 minutes.
- Native pool state was ONLINE, the expected pool was present, eight dataset
  property rows and six mounted filesystems were observed, and six datasets
  returned logical I/O rates. Parent datasets correctly had no mount sample.
- All six ARC graphs returned actual data; only the idle demand-data ratio was
  undefined. The live ARC maximum matched 32 GiB. Zero observed I/O and memory
  pressure event rates were valid measured zeros, not missing-data fallbacks.
- Twelve synthetic scenarios with 30 PromQL assertions passed using the existing
  `promtool`: normal data, missing pool, node failure, native collector failure,
  FAULTED pool, missing cached diagnostic, exporter failure, missing filesystem,
  filesystem error, all metrics absent, idle ratios, and vanished dataset counters.
  These checks did not change services, disconnect the DAS, or export the pool.
- Grafana's file provider reloaded successfully. Its API confirmed all 68 panels
  and all variables match the repository, with the original 47 panels and original
  selectors unchanged. Browser checks verified actual table values, status
  mappings, graph units, mount observations, and All/single/multiple dataset
  selections. The selector uses Prometheus's native variable interpolation so
  dataset names containing `/` remain valid PromQL strings.
- All nine Prometheus scrape targets remained up. No service recreation, ZFS
  configuration change, alert-rule change, or hardware test was needed.

The pre-change dashboard and documentation are backed up under
`${HOMELAB_STATE_DIR}/storage-monitoring/rollback-zfs-dashboard-20261214T152257Z`.
Restore only the saved dashboard and documentation to undo this extension, then
reload the existing dashboard provider; preserve all runtime databases.

Provision dashboard changes through the existing file provider; reload via
Grafana's admin provisioning API or allow its normal polling interval. Confirm
`/api/dashboards/uid/homelab-storage` reports `provisioned: true`, contains the
updated panels and selectors, and preserves every original panel definition.
Grafana and Prometheus state remain on the host's NVMe root filesystem. Dashboard
changes add no dependencies on a DAS mount and do not alter monitoring services.

### ZFS Deployment And Validation

From the repository root on Ubuntu, after saving a rollback copy of the two
configuration files outside Git:

```bash
docker compose config --quiet
docker compose exec -T prometheus promtool check config /etc/prometheus/prometheus.yaml
docker compose pull zfs-exporter
docker compose up -d --no-deps zfs-exporter
docker compose up -d --no-deps --force-recreate prometheus
docker compose exec -T prometheus promtool check config /etc/prometheus/prometheus.yaml
docker compose exec -T prometheus promtool query instant http://localhost:9090 'up'
docker compose exec -T prometheus promtool query instant http://localhost:9090 'zfs_pool_health{pool="tank"}'
docker compose exec -T prometheus promtool query instant http://localhost:9090 'count by (__name__) ({job="zfs-exporter",__name__=~"zfs_.*"})'
docker compose exec -T prometheus promtool query instant http://localhost:9090 'zfs_dataset_keystatus{pool="tank"}'
docker compose exec -T prometheus promtool query instant http://localhost:9090 'zfs_scrape_collector_success'
docker compose logs --tail=100 zfs-exporter
```

Recreating only Prometheus ensures its single-file bind mount uses the new
configuration inode if deployment replaced the file. A reload alone can keep
the previous mount. Revalidate inside the container after recreation.

Acceptance on 2026-12-14: full Compose validation passed on macOS with
`.env.example` and on Ubuntu with the existing environment. Promtool accepted the
configuration and all 18 existing recording rules. The exporter started with no
warnings/errors or restarts; both enabled collectors reported success 1.
Prometheus scraped all 83 ZFS series, including ONLINE `tank` and eight filesystems;
an observed scrape took about 24 ms. All nine scrape targets were up. Grafana and
all pre-existing containers except the intentionally recreated Prometheus kept
their container IDs and remained running. No DAS disconnection, pool export,
scrub, benchmark, or destructive test was performed.

The pre-deployment configuration and container inventory were saved under
`${HOMELAB_STATE_DIR}/zfs-exporter/rollback-20261214T124750Z`. To roll back, stop
and remove only the zfs-exporter service with Compose while its definition still
exists, restore the saved Compose and Prometheus files, then recreate only
Prometheus. Preserve all runtime databases.

## Deployment And Validation

Run Compose validation on Ubuntu, not as proof of hardware behavior on macOS:

```bash
docker compose config --quiet
docker compose up -d --no-deps --force-recreate smartctl-exporter node-exporter prometheus
docker compose restart grafana
docker compose exec prometheus promtool check config /etc/prometheus/prometheus.yaml
docker compose exec prometheus promtool check rules /etc/prometheus/storage-recording-rules.json
docker compose exec prometheus promtool query instant http://localhost:9090 'storage_group_detected_drives'
```

After startup/scraping, verify the discovered NVMe inventory, four DAS members,
the corresponding group counts, and native SMART data for each. Check Grafana queries and
alert evaluation without inducing hardware failures or running disk tests.
Grafana provisioning `deleteRules` entries remove only the explicitly listed
alert UIDs and leave unrelated rules unchanged.

## Runtime State And Rollback

An operational rollback archive containing configuration and the user crontab is
available on the NUC at
`/home/vinser52/homelab/state/storage-monitoring/rollback-native-20261212T181030Z`.

Grafana and Prometheus store runtime data under `${HOMELAB_STATE_DIR}`.
Backups and diagnostic artifacts under `${HOMELAB_STATE_DIR}/storage-monitoring`
are not active metric sources. Preserve them until their retention is reviewed.

Before configuration changes, save a rollback archive. Review an archive's
contents before restoring it: configuration, service dependencies, and any host
schedules must be compatible. Recreate only affected monitoring containers.
Never replace or delete the live Prometheus/Grafana databases during a
configuration rollback.
