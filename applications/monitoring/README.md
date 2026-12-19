# Monitoring

Monitoring provides historical host, storage, container, Intel GPU, reverse proxy, DNS, and gateway metrics for the HomeLab using Prometheus, Grafana, node-exporter, smartctl-exporter, zfs-exporter, cAdvisor, intel-gpu-exporter, Caddy's built-in metrics endpoint, technitium-exporter, and fritz-exporter.

Public URL:

```text
https://grafana.home.arpa
```

Only Grafana is exposed through Caddy. Prometheus, smartctl-exporter, zfs-exporter, cAdvisor, intel-gpu-exporter, technitium-exporter, and fritz-exporter stay internal on the Docker `proxy` network and do not publish ports directly to the LAN. Caddy metrics are exposed only on an internal metrics handler at `caddy:2019`. node-exporter uses the host network namespace so it can report the Ubuntu host's real network interfaces; as a result, its read-only metrics endpoint listens on the HomeLab server at port `9100`.

## Components

| Service | Purpose | Internal endpoint |
| --- | --- | --- |
| Grafana | Dashboards and metrics UI | `grafana:3000` |
| Prometheus | Metrics database and scraper | `prometheus:9090` |
| node-exporter | Ubuntu host metrics exporter | `homelab-server.home.arpa:9100` |
| smartctl-exporter | Physical NVMe and USB/SATA drive health | `smartctl-exporter:9633` |
| zfs-exporter | `tank` pool and filesystem properties | `zfs-exporter:9134` |
| cAdvisor | Container metrics exporter | `cadvisor:8080` |
| intel-gpu-exporter | Intel i915 GPU performance exporter | `intel-gpu-exporter:9100` |
| Caddy metrics | Reverse proxy metrics endpoint | `caddy:2019` |
| technitium-exporter | Technitium DNS metrics exporter | `technitium-exporter:9105` |
| fritz-exporter | FritzBox gateway metrics exporter | `fritz-exporter:9787` |

## Authentication

Grafana uses Authentik's Generic OAuth/OIDC integration at `https://auth.home.arpa`.
Personal users authenticate to Authentik; their Grafana accounts are created on
the first permitted OIDC login. Public Grafana sign-up remains disabled. The
login page offers both **Sign in with Authentik** and the local password form;
the local Grafana `admin` account provides recovery access independently of Authentik.

Authentik permits OIDC login through either Grafana group. Grafana then evaluates
`GF_AUTH_GENERIC_OAUTH_ROLE_ATTRIBUTE_PATH` in [compose.yaml](compose.yaml)
on each OIDC login.

| Grafana group membership | Application entitlement | Result |
| --- | --- | --- |
| Neither group | None | OIDC login denied |
| `grafana-users` only | None | Viewer |
| `grafana-admins`, with or without `grafana-users` | `Grafana Server Admins` | Server administrator and organization Admin |

`homelab-users` alone grants no Grafana access. Grafana assigns `Viewer` to
anyone admitted without the admin entitlement. A direct application binding
would let a user keep signing in after removal from both groups.

Grafana validates ID token signatures using
`https://auth.home.arpa/application/o/grafana/jwks/`, uses PKCE, and refreshes access
tokens through the `offline_access` scope. It trusts HTTPS through the shared
`/etc/homelab-ca/caddy-root.crt` mount. `SSL_CERT_DIR` includes the shared directory
and the standard `/etc/ssl/certs` directory because JWKS retrieval uses Go's
default HTTP client independently of Generic OAuth's `tls_client_ca`.

Grafana logout ends its own session; an existing Authentik SSO session can permit
another login without a password prompt.

## Authentik Setup

Follow [Authentik group setup](../../infrastructure/authentik/README.md#group-setup)
to create the groups and assign personal accounts. Use an active account with
a nonempty email address.

Under **Applications > Applications > New Application**, create the following
application/provider pair:

| Setting | Value |
| --- | --- |
| Application name / slug | `Grafana` / `grafana` |
| Launch URL | `https://grafana.home.arpa` |
| Policy engine mode | `Any` |
| Provider type | OAuth2/OpenID Connect |
| Client type | Confidential |
| Grant Types | Authorization Code and Refresh Token only |
| Authentication flow | Leave unset to use the brand default (`default-authentication-flow`) |
| Authorization flow | `default-provider-authorization-explicit-consent` |
| Invalidation flow | `default-provider-invalidation-flow` |
| Redirect URI | Strict, Authorization: `https://grafana.home.arpa/login/generic_oauth` |
| Signing key | Select an existing Authentik signing key for asymmetric JWT signing |
| Issuer mode | Per-provider issuer, based on the application slug |

Keep the `openid`, profile, and email scope mappings selected and add the application
entitlements and `offline_access` scope mappings. Grafana requests
`openid profile email entitlements offline_access`. Keep claims included in the
ID token; no token encryption key is needed. Leave token lifetimes at their defaults.

1. On the wizard's bindings step, bind the groups `grafana-users` and
   `grafana-admins` to the application. Keep both bindings enabled with
   **Negate Result** off. An application without bindings permits every user.
2. Under **Application entitlements**, create `Grafana Server Admins`. The
   name must match the Compose role expression exactly. Expand the entitlement
   and bind only `grafana-admins`.
3. Check **Policy / Group / User Bindings** for the two group bindings and
   **Application entitlements** for the single admin group binding. Keep
   both lists free of direct user bindings.

Copy the provider's Client ID and Client Secret into the server's local `.env`
as `GRAFANA_OIDC_CLIENT_ID` and `GRAFANA_OIDC_CLIENT_SECRET`. These are confidential
OAuth client credentials, separate from the Homepage widget's API token.
Compose requires both values. Keep them out of Git.

Prepare the public CA directory as described in
[TLS](../../docs/tls.md#container-ca-trust) before starting Grafana. Changing its
environment or mounts requires container recreation.

References: [Authentik integration](https://integrations.goauthentik.io/monitoring/grafana/),
[Grafana Generic OAuth](https://grafana.com/docs/grafana/latest/setup-grafana/configure-access/configure-authentication/generic-oauth/).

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

Storage dashboard, recording-rule, and alert-rule configuration is maintained directly in Git. See [Storage Monitoring](../../docs/storage-monitoring.md#deployment-and-validation) for maintenance and validation.

Dashboards:

| Dashboard | Purpose |
| --- | --- |
| `Host Metrics Overview` | Ubuntu host CPU, memory, filesystem, load, and network metrics. |
| `Storage Overview` | Drive identity, SMART health, temperatures, SSD endurance, HDD errors, filesystems and physical disk/DAS I/O, plus native ZFS pool state, potentially cached pool/dataset properties, host-wide ARC, and logical dataset I/O. |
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

`Storage Overview` uses unmodified smartctl-exporter v0.15.0 and node-exporter.
Collection is managed by Docker Compose. The dashboard focuses on the internal
Samsung NVMe SSD and four TerraMaster DAS HDDs; the standalone USB test drive is
outside its inventory.

zfs-exporter v2.5.2 additionally collects `tank` pool properties and filesystem capacity, usage, compression ratio, and encryption key status every 15 seconds. The official image uses host OpenZFS tools through `/:/host:ro,rslave` and `/dev/zfs`, with only `SYS_CHROOT`, `SETUID`, and `SETGID`. Its 8-second deadline is shorter than the 10-second scrape timeout. Snapshot and volume collectors are disabled because the current pool contains only filesystems. Existing node-exporter ARC, state, and dataset I/O collection stays unchanged. See [ZFS Metrics](../../docs/storage-monitoring.md#zfs-metrics) for the exact metric inventory, deployment steps, and caching/availability limitations. Storage Overview now uses the exporter properties alongside native pool state, ARC, and dataset I/O; existing alerts remain unchanged. The ZFS dataset selector is independent of the physical-storage filters. See [Storage Overview ZFS Panels](../../docs/storage-monitoring.md#storage-overview-zfs-panels) for display semantics and validation.

### Inventory And Device Access

`config/prometheus/storage-recording-rules.json` discovers internal NVMe
namespaces and DAS HDDs from native device metadata. The DAS is selected by its
USB connection path, not disk serials; moving it to another host port requires
checking the selector. Serials and WWNs are runtime labels, not repository
configuration. Replacing a disk does not require updating a serial list.

smartctl-exporter discovers devices at startup and uses its default intervals:
SMART polling every 60 seconds and device rescanning every ten minutes.
Prometheus scrapes its cached metrics every minute. Automatic discovery can
include other drives without adding them to Storage Overview. The standby
safeguard remains enabled, but discovery/bridge behavior is hardware-dependent.

The exporter retains its existing read-only live `/dev` mount, read-access
device-cgroup rules, root user, and `SYS_RAWIO`/`SYS_ADMIN` capabilities.
These permit SATA passthrough, NVMe ioctls, and discovery of newly attached devices.
A read-only mount does not prohibit all hardware ioctls; this container is trusted
host-hardware software. It does not use privileged mode, the Docker socket, host
networking, or host PID visibility. No additional device permissions were added.

node-exporter reads host udev information through its existing read-only host
mount. Recording rules carry discovered serial/WWN identity into I/O metrics,
avoiding hardcoded `sda` names. DAS aggregates include only HDDs on the selected
DAS path. NVMe and DAS drives share the Storage group/Drive filters; filesystem
selection remains independent.

### Dashboard And Alerts

The dashboard keeps collection status, inventory, group drive counts, SMART health,
temperatures, ATA sector/error attributes, NVMe health/endurance/spare, filesystems,
DAS and individual-disk performance, and lifetime statistics.

- SMART health is the manufacturer's last accepted assessment, not a guarantee
  that every historical error counter is zero.
- ATA error panels use raw attributes 5/10/187/197/198/199 as appropriate.
  Pending sectors are a gauge, not a monotonic event counter.
- Seagate attribute 188 is decoded into three unsigned 16-bit words by recording
  rules, not a Python parser. Attribute 200 is a vendor pressure limit, not a
  helium percentage.
- NVMe lifetime bytes are native exporter values. For the configured Seagate
  HDDs, lifetime LBA counts are multiplied by logical, not physical, block size.
- Missing snapshot data is Unavailable, never a fabricated Passed or zero.
  Estimated increases need two samples and only describe available history.
- HDD temperature thresholds remain 45 C warning and 50 C critical. They do
  not apply to the NVMe SSD.

Eight Grafana rules cover HDD temperatures, SMART failure, low storage-group
drive counts, pending/uncorrectable sectors, new ATA errors, and command-timeout
fields. Notification delivery remains unconfigured.

Expected counts are four DAS HDDs and at least one internal NVMe namespace.
Count checks cannot identify a specific missing drive or detect a same-count
replacement. A disconnected drive disappears from the discovered Drive filter.

**Accepted limitation:** exporter HTTP availability, cached SMART status, and
cached smartctl exit status do not prove a successful recent physical read.
v0.15.0 can retain previous readings after failures. Disk presence only confirms
that Linux sees a discovered serial/WWN; it does not prove SMART access.
Inspect exporter logs and host smartd warnings for failures. There are no
physical-read freshness, sleep-state, detailed self-test, or kernel-transport
panels/alerts in this design.

SMART test scheduling and ZFS maintenance belong to the Ubuntu host, separately
from Docker monitoring. This deployment does not configure or start either.

### Storage Deployment And Validation

See [Storage Monitoring](../../docs/storage-monitoring.md) for deployment and
rollback. Configuration is directly maintained in Git.

On the Ubuntu server:

```bash
docker compose config --quiet
docker compose up -d --no-deps --force-recreate smartctl-exporter node-exporter prometheus
docker compose restart grafana
docker compose exec prometheus promtool check config /etc/prometheus/prometheus.yaml
docker compose exec prometheus promtool check rules /etc/prometheus/storage-recording-rules.json
docker compose logs --tail=100 smartctl-exporter
docker compose exec prometheus promtool query instant http://localhost:9090 'up{job=~"smartctl-exporter|node-exporter"}'
docker compose exec prometheus promtool query instant http://localhost:9090 'storage_group_detected_drives'
```

Allow startup, the first scrape, and recording-rule evaluation before checking
results. Expect four DAS HDDs and the internal NVMe. Confirm discovered inventory,
group counts, and the DAS aggregate in Grafana. No physical hotplug, benchmark, or
drive self-test is required for validation.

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

The exporter samples the GPU every five seconds, and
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

The Compose service explicitly sets `FRITZ_LISTEN_ADDRESS=0.0.0.0` for Prometheus scraping over Docker networking. Extended per-host information is disabled because it can take 20+ seconds on busy networks. The Prometheus scrape interval is 15 seconds so short WAN bursts, such as speed tests, are more likely to be visible without enabling expensive per-host polling.

WAN traffic panels select `counter_source="addon_infos_64"` so totals from the 64-bit API are not mixed with the older counter source. Each traffic window remains empty until enough matching history exists; older series remain stored in Prometheus.

## Validation

Verify authentication through the public Grafana URL:

- Start a fresh OIDC login as a member of `grafana-admins` and confirm server
  administrator privileges, the organization Admin role and dashboard access.
- With a member of `grafana-users` outside `grafana-admins`, verify the Viewer
  role and absence of server administration privileges.
- Confirm OIDC login is denied for accounts outside both groups, including `akadmin`.
- Confirm the local Grafana `admin` account can sign in with its password.
- Confirm Grafana logout ends the Grafana session; the Authentik SSO session
  remains independent.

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
