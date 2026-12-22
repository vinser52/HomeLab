# Services

This document records naming and folder conventions for current and future HomeLab services.

## Naming Convention

Services should use names under `home.arpa`:

| Service | DNS name |
| --- | --- |
| DNS Web UI | `dns.home.arpa` |
| Identity | `auth.home.arpa` |
| Homepage | `homepage.home.arpa` |
| Jellyfin | `jellyfin.home.arpa` |
| Prowlarr | `prowlarr.home.arpa` |
| Radarr | `radarr.home.arpa` |
| Sonarr | `sonarr.home.arpa` |
| Immich | `immich.home.arpa` |
| Grafana | `grafana.home.arpa` |
| OpenSpeedTest | `speedtest.home.arpa` |
| Glances | `glances.home.arpa` |
| Uptime Kuma | `status.home.arpa` |

The wildcard DNS record `*.home.arpa -> 192.168.178.2` means new application names should not require DNS changes. Caddy decides which container receives each HTTP request.

Machine names such as `homelab-server.home.arpa` belong to infrastructure hosts, not this service naming table.

`homepage.home.arpa` is the stable public contract for the HomeLab dashboard. Homepage is the current implementation and can be replaced later without changing the client-facing URL.

`speedtest.home.arpa` is the stable public contract. OpenSpeedTest is the current implementation and can be replaced later without changing the client-facing URL.

`glances.home.arpa` is the stable public contract for live host monitoring. Glances is the current implementation and can be replaced later without changing the client-facing URL.

`status.home.arpa` is the stable public contract for service availability monitoring. Uptime Kuma is the current implementation and can be replaced later without changing the client-facing URL.

`jellyfin.home.arpa` is the stable public contract for local media streaming. Jellyfin is the current implementation and can be replaced later without changing the client-facing URL.

`grafana.home.arpa` is the stable public contract for historical HomeLab metrics dashboards. Grafana is the current UI implementation. Prometheus and node-exporter are internal implementation details and are not exposed directly to the LAN.

## Folder Convention

| Path | Purpose |
| --- | --- |
| `infrastructure/<implementation>/` | Platform services such as DNS and reverse proxy implementations. |
| `applications/<service>/` | User-facing application stacks. |

Current infrastructure:

| Path | Status |
| --- | --- |
| `infrastructure/technitium/` | Current DNS implementation. |
| `infrastructure/caddy/` | Current HTTP reverse proxy. |
| `infrastructure/authentik/` | Local identity and application authentication. |

Current applications:

| Path | Status |
| --- | --- |
| `applications/homepage/` | Current implementation of `homepage.home.arpa`. |
| `applications/openspeedtest/` | Current implementation of `speedtest.home.arpa`. |
| `applications/glances/` | Current implementation of `glances.home.arpa`. |
| `applications/uptime-kuma/` | Current implementation of `status.home.arpa`. |
| `applications/jellyfin/` | Current implementation of `jellyfin.home.arpa`. |
| `applications/immich/` | Personal photo libraries at `immich.home.arpa`. |
| `applications/prowlarr/` | Indexer management at `prowlarr.home.arpa`. |
| `applications/radarr/` | Movie library management at `radarr.home.arpa`. |
| `applications/sonarr/` | Series library management at `sonarr.home.arpa`. |
| `applications/monitoring/` | Current implementation of `grafana.home.arpa` and historical host metrics. |

## Runtime Data

The repository contains desired configuration only. Persistent service state belongs under `${HOMELAB_STATE_DIR}`, which defaults to `/homelab/state`.

Current state paths:

| Service | State path |
| --- | --- |
| Caddy | `${HOMELAB_STATE_DIR}/caddy/` |
| Technitium | `${HOMELAB_STATE_DIR}/technitium/` |
| Authentik | `${HOMELAB_STATE_DIR}/authentik/` |
| Uptime Kuma | `${HOMELAB_STATE_DIR}/uptime-kuma/` |
| Jellyfin | `${HOMELAB_STATE_DIR}/jellyfin/` |
| Immich | `${HOMELAB_STATE_DIR}/immich/` |
| Prowlarr | `${HOMELAB_STATE_DIR}/prowlarr/config` |
| Radarr | `${HOMELAB_STATE_DIR}/radarr/config` |
| Sonarr | `${HOMELAB_STATE_DIR}/sonarr/config` |
| Grafana | `${HOMELAB_STATE_DIR}/grafana/` |
| Prometheus | `${HOMELAB_STATE_DIR}/prometheus/` |

User storage belongs under `${HOMELAB_STORAGE_DIR}`, which defaults to `/homelab/storage`. Jellyfin mounts `${HOMELAB_STORAGE_DIR}/media` read-only. See [Storage Layout](storage-layout.md) for the application mounts.

## Application Onboarding

1. Create `applications/<service>/` with a README and a Compose file.
2. Include the service's Compose file in the root `compose.yaml`.
3. Attach the application service to the Caddy/proxy Docker network.
4. Add a Caddy route for `service.home.arpa`.
5. Start the updated stack with Docker Compose.

No DNS change should be needed for normal application names because `*.home.arpa` already points to the HomeLab server.

## Port Publishing Rule

Caddy is the single HomeLab HTTP entrypoint. Application HTTP ports should not be published directly to the LAN once a service is behind Caddy. Caddy should reach application containers through Docker networks and service names.

Direct application port publishing is acceptable only for short-lived testing or troubleshooting, and should be removed once the service is routed through Caddy.

Caddy publishes HTTP on port `80` and HTTPS on port `443`. HTTPS is preferred for HomeLab web services and uses Caddy's internal CA.

## Homepage

Homepage is reachable at:

```text
https://homepage.home.arpa
```

Caddy routes `homepage.home.arpa` to the `homepage` Docker service on port `3000`. The Homepage container does not publish ports directly to the LAN and is reachable only through Caddy.

Homepage uses [Authentik OIDC](../applications/homepage/README.md#authentication) for members of `homelab-users`. Dashboard configuration lives in `applications/homepage/config/`. OIDC credentials, the session secret and widget tokens stay in the server's local `.env`.

Homepage gets live host metrics from Glances over the internal Docker `proxy` network.

The DNS card also uses Homepage's Technitium widget over Docker networking at `http://technitium:5380`. The widget authenticates with the shared Technitium monitoring API token stored only in local `.env` as `TECHNITIUM_API_TOKEN`; Compose passes that token into Homepage using the variable name expected by the Homepage widget.

## OpenSpeedTest

OpenSpeedTest is reachable at:

```text
https://speedtest.home.arpa
```

Caddy routes `speedtest.home.arpa` to the `openspeedtest` Docker service on port `3000`. The OpenSpeedTest container does not publish ports directly to the LAN and is reachable only through Caddy.

## Glances

Glances is reachable at:

```text
https://glances.home.arpa
```

Caddy routes `glances.home.arpa` to the `glances` Docker service on port `61208`. The Glances container does not publish ports directly to the LAN and is reachable only through Caddy.

Glances provides lightweight live monitoring for the HomeLab server. It is used by Homepage for current host metrics. Prometheus and Grafana are intentionally deferred until historical metrics or alerting become necessary.

## Uptime Kuma

Uptime Kuma is reachable at:

```text
https://status.home.arpa
```

Caddy routes `status.home.arpa` to the `uptime-kuma` Docker service on port `3001`. The Uptime Kuma container does not publish ports directly to the LAN and is reachable only through Caddy.

Uptime Kuma monitors HomeLab service availability, response time, uptime history, and local status. Its configuration and history live under `${HOMELAB_STATE_DIR}/uptime-kuma/data`, which is runtime data and intentionally ignored by Git.

Initial monitors should be added manually through the Uptime Kuma UI:

| Monitor | URL |
| --- | --- |
| Homepage | `http://homepage:3000/api/healthcheck` |
| DNS Web UI | `https://dns.home.arpa` |
| OpenSpeedTest | `https://speedtest.home.arpa` |
| Glances | `https://glances.home.arpa` |
| Immich | `https://immich.home.arpa/api/server/ping` |

The Homepage check uses the internal health endpoint to avoid following a login redirect. For HTTPS monitors, ensure Uptime Kuma trusts the Caddy root CA. Notifications and public status pages are intentionally not configured yet.

## Jellyfin

Jellyfin is reachable at:

```text
https://jellyfin.home.arpa
```

Caddy routes `jellyfin.home.arpa` to the `jellyfin` Docker service on port `8096`. The Jellyfin container does not publish port `8096` directly to the LAN and is reachable only through Caddy.

Jellyfin stores runtime state under `${HOMELAB_STATE_DIR}/jellyfin/config` and `${HOMELAB_STATE_DIR}/jellyfin/cache`. It mounts media read-only from `${HOMELAB_STORAGE_DIR}/media` so the existing `Movies` and `Series` layout remains the source of truth.

## Immich

Caddy serves `https://immich.home.arpa` through `immich-server:2283`.
Members of `homelab-users` sign in exclusively through Authentik. The `immich-admins`
group grants administrative rights on OIDC login. See [Immich](../applications/immich/README.md)
for the first administrator login, managed library and recovery procedure.

## Media Management

Prowlarr, Radarr, and Sonarr are reachable through Caddy at `https://prowlarr.home.arpa`, `https://radarr.home.arpa`, and `https://sonarr.home.arpa`. Their internal HTTP addresses are `prowlarr:9696`, `radarr:7878`, and `sonarr:8989`; none publish host ports.

Prowlarr manages indexers. Radarr scans and manages `${HOMELAB_STORAGE_DIR}/media/Movies` at `/data/media/Movies`; Sonarr uses `${HOMELAB_STORAGE_DIR}/media/Series` at `/data/media/Series`. Both need write access for library management. Runtime configuration, API keys, and databases live outside Git under the state paths above.

Existing media is imported as unmonitored with renaming disabled. See [Media Management Setup](media-management.md) for deployment and UI configuration. Homepage has links for all three, Radarr and Sonarr widgets for library, wanted, and queue counts, and a Prowlarr widget for indexer query, grab, and failure counts. Widget API keys stay in the server's local `.env`; see [Homepage](../applications/homepage/README.md#radarr-and-sonarr-widgets) and [Prowlarr widget setup](../applications/homepage/README.md#prowlarr-widget). Uptime Kuma monitors may be added manually after authentication and routing are verified.

## Monitoring

Grafana is reachable at:

```text
https://grafana.home.arpa
```

Caddy routes `grafana.home.arpa` to the `grafana` Docker service on port `3000`. Grafana does not publish port `3000` directly to the LAN and is reachable only through Caddy.

Prometheus, smartctl-exporter, cAdvisor, intel-gpu-exporter, technitium-exporter, and fritz-exporter stay internal on the Docker `proxy` network. Grafana reads Prometheus at `http://prometheus:9090`. Prometheus scrapes cAdvisor at `cadvisor:8080`, intel-gpu-exporter at `intel-gpu-exporter:9100`, Caddy's internal metrics endpoint at `caddy:2019`, technitium-exporter at `technitium-exporter:9105`, and fritz-exporter at `fritz-exporter:9787`. node-exporter uses host networking so it can report the Ubuntu host's real network interfaces, and Prometheus scrapes it at `homelab-server.home.arpa:9100`.

Grafana stores runtime state under `${HOMELAB_STATE_DIR}/grafana/data`. Prometheus stores its time-series database under `${HOMELAB_STATE_DIR}/prometheus/data` with a retention period of 90 days and a size cap of 20GB.

Desired monitoring configuration lives in Git under `applications/monitoring/config/`. Grafana provisioning creates the Prometheus datasource and loads committed dashboards. Dashboards created through the Grafana UI live in Grafana runtime state unless they are exported and committed.

node-exporter is configured to report Ubuntu host metrics while running as a container. It uses host network and PID visibility, mounts the host root filesystem read-only at `/host`, uses `--path.rootfs=/host`, and excludes pseudo-filesystems, Docker overlay mounts, Ubuntu Snap mounts, and container runtime paths from filesystem metrics. It does not use `privileged: true` or the Docker socket. Host networking is intentionally allowed only for node-exporter because Linux network counters are network-namespace scoped; without it, the network dashboard shows the container interface instead of the host NIC.

The `Host Metrics Overview` dashboard includes CPU, memory, filesystem, load, network throughput, packet rate, network errors and drops, and interface state. Network panels filter out loopback, Docker bridge, and `veth` interfaces in PromQL so the default dashboard focuses on physical host networking while preserving the raw metrics for future troubleshooting.

The `Container Metrics Overview` dashboard shows per-container CPU, memory, network throughput, filesystem usage, and filesystem I/O. cAdvisor provides these metrics with read-only host and Docker runtime mounts, without Docker socket access or privileged mode.

The `Intel GPU Overview` dashboard shows i915 engine utilization, wait and
semaphore activity, frequency, power when supported, and integrated memory
controller bandwidth. intel-gpu-exporter reads `/dev/dri` with only
`CAP_PERFMON`; all other capabilities are dropped, its filesystem is read-only,
and it has no Docker socket, host PID, host network, or privileged access.

The `Reverse Proxy Overview` dashboard shows Caddy target health, HTTP request rate, response status, request duration, requests in flight, and Caddy process CPU and memory usage. It observes the HomeLab HTTP/HTTPS entrypoint without exposing Caddy's metrics endpoint through a public service name or Caddy's admin API.

The `DNS Server Overview` dashboard is adapted from Grafana dashboard `24555` for `guycalledseven/technitium-dns-prometheus-exporter`. It shows Technitium API health, realtime DNS query counters, cache and block ratios, dashboard-window query statistics, zones, DHCP leases, protocols, query types, and top clients/domains. technitium-exporter uses the shared Technitium monitoring API token stored only in local `.env`.

The `Network Gateway Overview` dashboard is adapted from Grafana dashboard `17751` for `pdreker/fritz_exporter`. It shows FritzBox target health, WAN link state, current WAN download and upload speed, WAN link capacity, WAN traffic accounting, router uptime, Wi-Fi channel, and Wi-Fi client metrics. The upstream dashboard's DSL and host-info-dependent panels are replaced with cable-compatible metrics for this HomeLab. The 24-hour, 30-day, and hourly traffic panels use observed counter deltas and remain empty until Prometheus has enough history for those windows. fritz-exporter uses the FritzBox TR-064 API with credentials stored only in local `.env`.

The `Monitoring Health` dashboard shows Prometheus scrape target health, scrape duration, scraped samples, active series, Prometheus DB size, and Prometheus process CPU and memory usage. It exists to confirm that the monitoring stack itself is healthy without mixing those checks into the host metrics dashboard.

The `Storage Overview` dashboard combines physical NVMe/USB-SATA health from unmodified `smartctl-exporter:9633` with filesystem and disk I/O metrics from node-exporter. Prometheus rules discover drive identities and use the DAS USB connection path for grouping; serials and WWNs are runtime labels. Eight Grafana storage rules evaluate supported health metrics; notification delivery is deferred. Cached SMART values do not prove a successful recent physical read. Detailed self-tests and kernel transport events are not collected. Host SMART scheduling and ZFS administration remain independent. See [Storage Monitoring](storage-monitoring.md).

The common overview and Storage group/Drive selectors include discovered
internal NVMe namespaces and HDDs on the configured DAS connection. NVMe details follow
the same selector, and only path-selected DAS members enter enclosure aggregates.
Missing native snapshot values show Unavailable, but cached values can remain
after read failures. HDD-specific temperature thresholds exclude NVMe.
