# Storage Monitoring

## Architecture

Storage is managed by the Ubuntu host. Docker monitoring observes it through
unmodified smartctl-exporter v0.15.0 and node-exporter; Prometheus stores metrics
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
disk and DAS I/O, filesystems, and supported lifetime counters.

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
