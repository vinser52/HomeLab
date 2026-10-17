# Monitoring

Monitoring provides historical host, storage, container, Intel GPU, reverse proxy, DNS, and gateway metrics for the HomeLab using Prometheus, Grafana, node-exporter, smartctl-exporter, cAdvisor, intel-gpu-exporter, Caddy's built-in metrics endpoint, technitium-exporter, and fritz-exporter.

Public URL:

```text
https://grafana.home.arpa
```

Only Grafana is exposed through Caddy. Prometheus, smartctl-exporter, cAdvisor, intel-gpu-exporter, technitium-exporter, and fritz-exporter stay internal on the Docker `proxy` network and do not publish ports directly to the LAN. Caddy metrics are exposed only on an internal metrics handler at `caddy:2019`. node-exporter uses the host network namespace so it can report the Ubuntu host's real network interfaces; as a result, its read-only metrics endpoint listens on the HomeLab server at port `9100`.

## Components

| Service | Purpose | Internal endpoint |
| --- | --- | --- |
| Grafana | Dashboards and metrics UI | `grafana:3000` |
| Prometheus | Metrics database and scraper | `prometheus:9090` |
| node-exporter | Ubuntu host metrics exporter | `homelab-server.home.arpa:9100` |
| smartctl-exporter | Physical NVMe and USB/SATA drive health | `smartctl-exporter:9633` |
| cAdvisor | Container metrics exporter | `cadvisor:8080` |
| intel-gpu-exporter | Intel i915 GPU performance exporter | `intel-gpu-exporter:9100` |
| Caddy metrics | Reverse proxy metrics endpoint | `caddy:2019` |
| technitium-exporter | Technitium DNS metrics exporter | `technitium-exporter:9105` |
| fritz-exporter | FritzBox gateway metrics exporter | `fritz-exporter:9787` |

## Runtime Data

Runtime state lives outside Git:

```text
${HOMELAB_STATE_DIR}/grafana/data
${HOMELAB_STATE_DIR}/prometheus/data
```

Grafana's runtime database stores local users, sessions, preferences, and dashboards created through the UI. Prometheus stores its time-series database under its state directory.

Before first start on the Ubuntu HomeLab server, create the state directories with the same owner used by the containers:

```bash
set -a
. ./.env
set +a
sudo install -d -o "${HOMELAB_UID:-1000}" -g "${HOMELAB_GID:-1000}" "${HOMELAB_STATE_DIR:-/homelab/state}/grafana/data"
sudo install -d -o "${HOMELAB_UID:-1000}" -g "${HOMELAB_GID:-1000}" "${HOMELAB_STATE_DIR:-/homelab/state}/prometheus/data"
```

If Docker already created these directories as `root`, fix ownership before restarting the services:

```bash
set -a
. ./.env
set +a
sudo chown -R "${HOMELAB_UID:-1000}:${HOMELAB_GID:-1000}" "${HOMELAB_STATE_DIR:-/homelab/state}/grafana/data"
sudo chown -R "${HOMELAB_UID:-1000}:${HOMELAB_GID:-1000}" "${HOMELAB_STATE_DIR:-/homelab/state}/prometheus/data"
docker compose up -d grafana prometheus
```

Git-managed desired configuration lives under:

```text
applications/monitoring/config/
```

Grafana provisioning config creates the Prometheus datasource and loads committed dashboards from `applications/monitoring/config/grafana/dashboards/`.

Initial dashboards:

| Dashboard | Purpose |
| --- | --- |
| `Host Metrics Overview` | Ubuntu host CPU, memory, filesystem, load, and network metrics. |
| `Storage Overview` | Drive identity, SMART health, temperatures, SSD endurance, HDD error totals and observed increases, filesystem space/inodes, and physical disk I/O. |
| `Container Metrics Overview` | Docker container CPU, memory, network, filesystem usage, and filesystem I/O. |
| `Intel GPU Overview` | Intel GPU engine utilization, frequency, power, wait state, and memory bandwidth. |
| `Reverse Proxy Overview` | Caddy request rate, response status, latency, in-flight requests, and process resource usage. |
| `DNS Server Overview` | Technitium DNS health, realtime query counters, cache/block ratios, zones, DHCP, protocols, query types, and top clients/domains. |
| `Network Gateway Overview` | FritzBox exporter health, WAN link state, current download/upload speed, link capacity, router uptime, Wi-Fi clients, and WAN traffic accounting. |
| `Monitoring Health` | Prometheus scrape health, scrape behavior, active series, DB size, and Prometheus process resource usage. |

`Network Gateway Overview` is adapted from Grafana dashboard `17751` for `pdreker/fritz_exporter`. The upstream dashboard expects DSL and per-host metrics, so the HomeLab version keeps the upstream layout and WAN/Wi-Fi panels but replaces DSL/PPP/host-info-dependent panels with cable-compatible FritzBox metrics. The 24-hour, 30-day, and hourly traffic panels use observed deltas from FritzBox WAN byte counters and stay empty until Prometheus has enough history for the requested time window.

## Host Metrics

node-exporter runs in a container but reports Ubuntu host metrics by using host network and PID visibility, mounting the host root filesystem read-only at `/host`, and using:

```text
--path.rootfs=/host
```

The container does not use `privileged: true` or the Docker socket. Host networking is an explicit exception for node-exporter because Linux network counters are network-namespace scoped; without host networking, node-exporter reports the container's `eth0` instead of the Ubuntu host's physical interfaces. Filesystem collector exclusions remove noisy pseudo-filesystems, Docker overlay mounts, Ubuntu Snap mounts, and container runtime paths so dashboard storage metrics focus on real host filesystems.

Prometheus preserves the public `homelab-server.home.arpa` scrape contract with
an explicit Docker `host-gateway` mapping. This avoids depending on Docker's
upstream DNS selection when the Ubuntu host has multiple resolvers and only
Technitium serves the local `home.arpa` zone. No LAN IP is hardcoded in the
monitoring stack.

## Storage Metrics

`Storage Overview` combines smartctl-exporter v0.15.0 with the existing
node-exporter. This reuses Prometheus history and the existing Grafana UI
instead of adding another disk dashboard or database. It creates no new state
directory, public hostname, or LAN port.

The exporter automatically discovers supported drives at startup and rescans
every five minutes. No per-drive `.env` settings or Compose device mappings
are needed. The initial test inventory is one NVMe SSD and one USB-connected
SATA HDD; adding or removing a USB HDD does not require a container restart.
Allow up to five minutes for rediscovery plus one minute for a Prometheus
scrape. Confirm this behavior on the actual Ubuntu host and USB bridge.

The exporter polls drive health every five minutes; Prometheus scrapes cached
metrics every minute. `--smartctl.powermode-check=standby` asks smartctl to skip
sleeping HDDs. Discovery itself can probe devices, so verify that both polling
and rescanning preserve standby on the actual USB bridge before relying on
spindown. An NVMe has no HDD spindown behavior.

### Device Access And Identity

Automatic discovery uses a read-only bind mount of the host's live `/dev`
directory. Device nodes and by-id symlinks created after container startup
are visible immediately. Docker device-cgroup rules grant read access to
block devices and character devices, including future devices. Character
access is needed because smartctl discovers NVMe controllers as character
devices with a major number dynamically assigned by Linux. This intentionally
allows broader hardware access than a fixed per-disk allowlist; it is the
collector-specific exception that enables automatic discovery and USB hotplug.
A read-only device-directory mount does not by itself restrict device ioctls.

The collector runs as root with only `SYS_RAWIO` for SATA passthrough and
`SYS_ADMIN` for NVMe admin ioctls. `SYS_ADMIN` is a broad capability; combined
with raw device visibility, this collector must be treated as trusted host
hardware software. All other capabilities are dropped. The process issues
SMART read commands; the cgroup additions grant no device write or mknod
permissions. These restrictions do not make arbitrary hardware ioctls harmless.
The container filesystem is read-only, privilege escalation is disabled, and
there is no Docker socket, host network, host PID namespace, or privileged mode.

`--smartctl.scan-device-type=by-id` prefers stable SATA/USB by-id paths where
available and smartctl avoids duplicate paths to the same SATA disk. On Linux,
NVMe discovery still uses controller paths such as `/dev/nvme0`. A missing
by-id link can also result in a SATA drive being identified by its kernel name.
The dashboard exposes model, serial, and firmware so the actual identity can
be checked after a reconnect or drive replacement. USB enclosure identifiers
can be reused across disks; check the serial reported by the drive too.
Changing labels starts separate history, while a reused kernel or enclosure
label can mix a replacement disk's history with its predecessor. This initial
integration does not rewrite all metric labels to embed the drive serial.

If `SMARTCTL_NVME_DEVICE` or `SMARTCTL_USB_DEVICE` was previously added to the
server's local `.env`, it is now unused and can be removed. An absent test HDD
no longer prevents the exporter from starting. When the TerraMaster D4-320
arrives, verify SMART passthrough for each drive and confirm that they are
discovered automatically; there is no device list to extend.

### Reading The Dashboard

- SMART, Ubuntu I/O disk, and filesystem selectors are independent. For example,
  SMART may use `nvme0` while disk I/O uses `nvme0n1`, and filesystems may be on
  partitions or logical volumes. This dashboard does not infer that mapping.
- The SMART pass/fail result is the manufacturer's assessment, not a summary of
  all error history. ATA attributes 5/197/198 show reallocated, pending, and
  offline-uncorrectable sectors; attributes 187/199 and the ATA error log show
  historical uncorrectable/interface errors. Vendor-specific raw read/seek-rate
  values are deliberately omitted from generic failure indicators.
- Historical error totals and new-error estimates are separate. The latter use
  `increase()` on monotonic event totals over the selected range, require two
  samples, and can be extrapolated. They only cover observed monitoring history;
  an existing nonzero lifetime total is not counted as a new event at startup.
- NVMe panels show critical warnings, endurance used, spare capacity alongside
  the drive's own spare threshold, lifetime writes, media errors, and error-log
  entries. Endurance percentage is not a remaining-life guarantee.
- Filesystem capacity uses bytes available to normal processes. Inode usage and
  read-only state are separate checks. Disk busy time is an activity measure;
  NVMe saturation also needs latency/throughput context. Idle periods have no
  average I/O latency instead of a misleading zero.
- Missing metrics remain `No data`; an ATA-only or NVMe-only panel being empty
  for the other drive type is expected. No shared temperature threshold is
  assumed for HDDs and NVMe drives.

**Collection limitation:** v0.15.0 retains its last accepted SMART JSON when a
later read fails or a disk is in standby. `up`, cached device inventory, SMART
status, and the cached smartctl return code do not prove freshness or detect
every read failure. Automatic rescanning removes drives that are no longer
found, but cached readings can persist until that rescan or while an
unresponsive drive still appears in the scan. The dashboard states the caching
limitation and shows a separate Ubuntu-visible disk count from node-exporter.
Check `node_disk_info` and exporter logs after unplugging a test disk; do not
treat retained SMART values as fresh readings. This initial integration does
not provide reliable per-drive freshness alerts.

The stock v0.15.0 collector does not request self-test logs and does not expose
the NVMe unsafe-shutdown count. Those fields are intentionally absent from the
dashboard. Self-test scheduling, self-test result collection, alert rules, and
notification delivery are deferred; dashboard colors do not send alerts.

### Storage Deployment And Validation

Run on Ubuntu after updating the checkout. No per-drive environment settings
are required:

```bash
docker compose config --quiet
docker compose up -d --force-recreate smartctl-exporter
docker compose exec prometheus promtool check config /etc/prometheus/prometheus.yaml
docker compose up -d --force-recreate prometheus
docker compose logs --tail=100 smartctl-exporter
docker compose exec prometheus promtool query instant http://localhost:9090 'up{job="smartctl-exporter"}'
docker compose exec prometheus promtool query instant http://localhost:9090 'smartctl_device'
docker compose exec prometheus promtool query instant http://localhost:9090 'smartctl_device_temperature{temperature_type="current"}'
docker compose exec prometheus promtool query instant http://localhost:9090 'smartctl_device_attribute{attribute_value_type="raw",attribute_id=~"5|187|197|198|199"}'
docker compose exec prometheus promtool query instant http://localhost:9090 'smartctl_device_media_errors'
```

Wait for the first successful scrape (up to a minute after startup).
`smartctl_device` should identify the expected models/serials. Compare exporter
readings with the host SMART reports, not just `up=1`. Inspect the actual
container scan without maintaining a manual list:

```bash
docker compose exec smartctl-exporter smartctl --scan-open -d by-id
```

For direct access checks, use the paths and types returned by that scan:
`docker compose exec smartctl-exporter smartctl -a -d <type> <path>`.
If a USB adapter is reported as `scsi`, confirm that smartctl's automatic type
handling returns the ATA attributes, as it does on the host; exporter v0.15.0
uses automatic type detection for such scanned devices.

If device permissions fail, inspect these commands and container logs before
adding access. Keep `privileged: true` disabled while diagnosing the specific
device access failure. A nonzero smartctl exit code can also report historical
errors; interpret its bitmask and output before diagnosing permissions.

Test automatic discovery with the nonessential USB test HDD after initial
readings are verified. Stop any applications using that HDD and unmount its
filesystems before disconnecting it. Record the exporter container ID, remove
the HDD, wait for the next rescan/scrape, and check that its `smartctl_device`
series disappears from an instant query. Reconnect it, wait again, and confirm
that the expected model/serial returns without recreating the container:

```bash
docker compose ps -q smartctl-exporter
docker compose logs --since=10m smartctl-exporter
docker compose exec prometheus promtool query instant http://localhost:9090 'smartctl_device'
```

The container ID should stay unchanged. Test standby separately from hotplug;
a sleeping HDD may legitimately keep cached values rather than disappearing.
Do not consider hotplug verified solely because Compose validation passes.

Grafana's existing file provisioning loads `Storage Overview` without a new
datasource. Allow its provisioning scan to run, then open
`https://grafana.home.arpa/d/homelab-storage`. If it is not loaded, restart only
Grafana with `docker compose restart grafana`. Rate panels need several host
samples. New-error estimates need at least two SMART samples; verify a
five-minute refresh before considering the collector tested. No stress test,
benchmark, or drive self-test is started by deployment.

## Container Metrics

cAdvisor reports per-container CPU, memory, network, filesystem usage, and filesystem I/O. It stays internal on the Docker `proxy` network and is scraped by Prometheus at `cadvisor:8080`.

cAdvisor does not use `privileged: true` or the Docker socket. It receives read-only access to the host root, `/var/run`, `/sys`, Docker runtime data, and disk metadata so it can inspect running containers.

## Intel GPU Metrics

intel-gpu-exporter wraps `intel_gpu_top` and exports i915 performance counters
to Prometheus. It receives the `/dev/dri` devices and only the Linux
`CAP_PERFMON` capability required to read performance counters. All other
capabilities are dropped, the container filesystem is read-only, and
`no-new-privileges` is enabled. The exporter does not use privileged mode, host
PID visibility, host networking, or the Docker socket.

The image is pinned to upstream release `v0.3.1` and its immutable linux/amd64
manifest digest. The exporter samples the GPU every five seconds, and
Prometheus uses a matching job-specific five-second interval to scrape it at
`intel-gpu-exporter:9100`. Other jobs retain the global 15-second interval. The
`Intel GPU Overview` dashboard shows engine busy/wait/semaphore activity,
actual and requested frequency, GPU and package power where the platform
exposes those counters, and integrated memory controller bandwidth. Some power
or bandwidth series may be absent when the hardware or kernel does not expose
the corresponding PMU counters.

## Reverse Proxy Metrics

Caddy exposes Prometheus metrics on an internal metrics handler at `caddy:2019/metrics`. Prometheus scrapes that endpoint from the Docker `proxy` network. The endpoint is not routed through Caddy, does not use Caddy's admin API, and is not published directly to the LAN.

The `Reverse Proxy Overview` dashboard shows request rate, response status, request duration, requests in flight, and Caddy process CPU and memory usage. These metrics observe the HomeLab HTTP contract boundary because Caddy is the only public HTTP/HTTPS entrypoint.

## DNS Metrics

technitium-exporter reports Technitium DNS metrics through the Technitium HTTP API. It stays internal on the Docker `proxy` network and is scraped by Prometheus at `technitium-exporter:9105`.

The exporter authenticates with the shared Technitium monitoring API token. Create a read-only Technitium user for monitoring, generate an API token for that user, and store it only in local `.env`:

```env
TECHNITIUM_API_TOKEN=
```

The exporter is configured for a single Technitium DNS server at `http://technitium:5380`, uses the Prometheus label `server="technitium"`, and reads Technitium dashboard-window metrics for `LastHour`. Its realtime metrics use Technitium v15 lifetime counters where available, which are better suited for Prometheus rates.

## Gateway Metrics

fritz-exporter reports FritzBox metrics over the local TR-064 API. It stays internal on the Docker `proxy` network and is scraped by Prometheus at `fritz-exporter:9787`.

The exporter authenticates with a dedicated FritzBox monitoring user. Store the credentials only in local `.env`:

```env
FRITZ_EXPORTER_USERNAME=homelab-monitoring
FRITZ_EXPORTER_PASSWORD=
```

fritz-exporter v3 listens on `127.0.0.1` by default, so the Compose service explicitly sets `FRITZ_LISTEN_ADDRESS=0.0.0.0` for Prometheus scraping over Docker networking. Extended per-host information is disabled because it can take 20+ seconds on busy networks. The Prometheus scrape interval is 15 seconds so short WAN bursts, such as speed tests, are more likely to be visible without enabling expensive per-host polling.

## Validation

Run Compose validation locally on the MacBook before deployment:

```bash
docker compose config --quiet
```

Runtime validation should be run on the Ubuntu HomeLab server after pulling the updated repository:

```bash
docker compose up -d
docker compose up -d --force-recreate caddy
docker compose up -d --force-recreate prometheus
docker compose ps
docker compose logs --tail=100 prometheus
docker compose logs --tail=100 grafana
docker compose logs --tail=100 node-exporter
docker compose logs --tail=100 smartctl-exporter
docker compose logs --tail=100 cadvisor
docker compose logs --tail=100 intel-gpu-exporter
docker compose logs --tail=100 caddy
docker compose logs --tail=100 technitium-exporter
docker compose logs --tail=100 fritz-exporter
docker compose exec prometheus promtool query instant http://localhost:9090 'up{job="node-exporter"}'
docker compose exec prometheus promtool query instant http://localhost:9090 'up{job="smartctl-exporter"}'
docker compose exec prometheus promtool query instant http://localhost:9090 'up{job="cadvisor"}'
docker compose exec prometheus promtool query instant http://localhost:9090 'up{job="intel-gpu-exporter"}'
docker compose exec prometheus promtool query instant http://localhost:9090 'gpumon_engine_usage{job="intel-gpu-exporter",attrib="busy"}'
docker compose exec prometheus promtool query instant http://localhost:9090 'up{job="caddy"}'
docker compose exec prometheus promtool query instant http://localhost:9090 'up{job="technitium-exporter"}'
docker compose exec prometheus promtool query instant http://localhost:9090 'technitium_up'
docker compose exec prometheus promtool query instant http://localhost:9090 'up{job="fritz-exporter"}'
docker compose exec prometheus promtool query instant http://localhost:9090 'fritz_wan_data_bytes_total'
```

`up{job="fritz-exporter"}` only confirms that Prometheus can scrape the exporter process. If fritz-exporter logs `Action Not Authorized`, the exporter is reachable but the FritzBox user lacks the rights needed for TR-064 metric calls. Expand the dedicated FritzBox monitoring user's local rights, restart fritz-exporter, and confirm that FritzBox metrics such as `fritz_wan_data_bytes_total` return data.

From a LAN client, validate the public service contract:

```bash
nslookup grafana.home.arpa
curl -k -I https://grafana.home.arpa
```

In Grafana, confirm that the Prometheus datasource is healthy and that these PromQL queries return data:

```promql
up{job="node-exporter"}
up{job="smartctl-exporter"}
smartctl_device
smartctl_device_temperature{temperature_type="current"}
up{job="intel-gpu-exporter"}
gpumon_engine_usage{attrib="busy"}
gpumon_frequency
node_uname_info
node_memory_MemAvailable_bytes
rate(node_cpu_seconds_total[5m])
node_filesystem_avail_bytes
rate(node_network_receive_bytes_total{device!~"lo|docker.*|br-.*|veth.*"}[5m])
container_memory_working_set_bytes
caddy_http_requests_total
technitium_up
rate(technitium_dns_realtime_queries_total[5m])
technitium_dns_queries_window
fritz_wan_data_bytes_total
fritz_wan_datarate_bytes
prometheus_tsdb_head_series
prometheus_tsdb_storage_blocks_bytes
```

The MVP is working when Grafana loads through Caddy, Prometheus reports the node-exporter, cAdvisor, intel-gpu-exporter, Caddy, technitium-exporter, and fritz-exporter targets as up, `Host Metrics Overview` shows Ubuntu host CPU, memory, filesystem, load, network throughput, packet rate, errors, drops, and interface state without noisy container filesystems or virtual network interfaces dominating the view, `Container Metrics Overview` shows per-container resource usage, `Intel GPU Overview` shows i915 engine utilization and frequency, `Reverse Proxy Overview` shows Caddy traffic and latency, `DNS Server Overview` shows Technitium DNS health and query metrics, `Network Gateway Overview` shows FritzBox WAN speed, capacity, traffic accounting, Wi-Fi, and router health metrics, and `Monitoring Health` shows the monitoring targets and Prometheus itself as healthy.
