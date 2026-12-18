# Architecture

This HomeLab is organized around contracts first and implementations second. The repository describes the intended platform behavior, while `.env`, `${HOMELAB_STATE_DIR}`, and `${HOMELAB_STORAGE_DIR}` describe one specific deployment.

## Layers

| Layer | Responsibility | Current implementation |
| --- | --- | --- |
| Environment | Physical network, router, DHCP, fixed leases, Wi-Fi, Ethernet. | FritzBox plus a fixed lease for the Ubuntu HomeLab server. |
| Platform | Shared services that applications rely on. | Docker Compose, Technitium DNS Server, Caddy, Authentik. |
| Application | User-facing services. | Homepage, OpenSpeedTest, Glances, Uptime Kuma, Jellyfin, Grafana, future Immich, Paperless, and similar apps. |
| Runtime data | Service state and user storage outside Git. | `/homelab/state` and `/homelab/storage` by default. |

## Environment Layer

The FritzBox owns routing, NAT, Wi-Fi, and DHCP. The HomeLab server receives `192.168.178.2` through a FritzBox DHCP reservation / fixed lease. This keeps the address stable while keeping the authoritative network configuration in the router.

The HomeLab server should use Ethernet as its primary and preferred network interface. Wi-Fi exists on the server but is not part of the current architecture and should normally remain unused or disabled unless a future use case is defined.

## Platform Layer

Docker Compose is the deployment mechanism. The root `compose.yaml` includes platform and application compose files from subdirectories.

Persistent service state is stored outside the Git repository under `${HOMELAB_STATE_DIR}`. User storage is stored separately under `${HOMELAB_STORAGE_DIR}`. Static desired configuration, such as the Caddyfile, Homepage YAML, and Glances config, stays in Git.

Current platform service:

| Service contract | Current implementation | Path |
| --- | --- | --- |
| DNS resolver and authoritative local zone | Technitium DNS Server | `infrastructure/technitium/` |
| HTTP/HTTPS reverse proxy | Caddy | `infrastructure/caddy/` |
| Local identity at `auth.home.arpa` | Authentik | `infrastructure/authentik/` |

Authentik provides local identity and application authentication. Its server and worker share a private PostgreSQL network; only these components can reach the database. Caddy is the HTTP entrypoint. The embedded proxy outpost handles proxy authentication without a Docker socket mount or a separate proxy deployment.

## Application Layer

Applications live in `applications/<service>/`. Each app should have its own compose file and should be reachable through Caddy once added.

Applications should not publish HTTP ports directly to the LAN except during short-lived testing. Caddy should reach application containers through Docker networks and service names.

Current application service:

| Service contract | Current implementation | Path |
| --- | --- | --- |
| `homepage.home.arpa` | Homepage | `applications/homepage/` |
| `speedtest.home.arpa` | OpenSpeedTest | `applications/openspeedtest/` |
| `glances.home.arpa` | Glances | `applications/glances/` |
| `status.home.arpa` | Uptime Kuma | `applications/uptime-kuma/` |
| `jellyfin.home.arpa` | Jellyfin | `applications/jellyfin/` |
| `prowlarr.home.arpa` | Prowlarr | `applications/prowlarr/` |
| `radarr.home.arpa` | Radarr | `applications/radarr/` |
| `sonarr.home.arpa` | Sonarr | `applications/sonarr/` |
| `grafana.home.arpa` | Grafana with Prometheus and node-exporter | `applications/monitoring/` |

## Contracts Over Implementations

Prowlarr, Radarr, and Sonarr are application services on the shared `proxy` network. Their web interfaces use Caddy's internal HTTPS. Prowlarr communicates with Radarr and Sonarr through Docker HTTP service names. This first phase manages the existing library; indexer selection and a download client are deferred. Radarr has write access only to Movies, Sonarr only to Series, and Prowlarr has no media mount. Jellyfin retains read-only media access. See [Media Management Setup](media-management.md).

The architecture should depend on service contracts rather than specific products. For example, applications need local DNS names to resolve and HTTP requests to route correctly; they should not need to know whether the DNS contract is fulfilled by Technitium, AdGuard Home, or another DNS service.

Technitium is the current DNS implementation. A future migration to AdGuard Home should preserve the same DNS contract:

| Contract item | Expected behavior |
| --- | --- |
| Local domain | `home.arpa` resolves only inside the local network. |
| Router record | `router.home.arpa` points to `192.168.178.1`. |
| HomeLab server record | `homelab-server.home.arpa` points to `192.168.178.2`. |
| Wildcard record | `*.home.arpa` points to `192.168.178.2`. |
| Client DNS | FritzBox DHCP announces `192.168.178.2` as the local DNS server. |

## Host Names vs Service Names

The local namespace separates infrastructure hosts from services. Host names identify physical or virtual machines. Service names identify applications.

Infrastructure hosts:

- `router.home.arpa`
- `homelab-server.home.arpa`
- Future example: `gpu-server.home.arpa`
- Future example: `backup-server.home.arpa`
- Future example: `build-server.home.arpa`

Services:

- `dns.home.arpa`
- `glances.home.arpa`
- `status.home.arpa`
- `jellyfin.home.arpa`
- `immich.home.arpa`
- `paperless.home.arpa`
- `grafana.home.arpa`

Applications should never expose which machine they run on. Today, `jellyfin.home.arpa` may be served by `homelab-server.home.arpa`. Later, it could route to `gpu-server.home.arpa`. Clients should continue using `jellyfin.home.arpa` either way.

## DNS And Caddy Boundaries

Caddy is the HomeLab HTTP/HTTPS reverse proxy. It routes names such as `dns.home.arpa`, `homepage.home.arpa`, `speedtest.home.arpa`, `glances.home.arpa`, `status.home.arpa`, `jellyfin.home.arpa`, or `immich.home.arpa` to the right container once a client has already resolved the name.

Caddy does not proxy DNS protocol traffic. DNS uses TCP/UDP port `53`, not HTTP/HTTPS, so DNS clients must reach the DNS service directly on the HomeLab server. Only Web UIs and application HTTP/HTTPS traffic belong behind Caddy.

The first infrastructure Web UI behind Caddy is Technitium at `https://dns.home.arpa`. Homepage is available at `https://homepage.home.arpa`, OpenSpeedTest is available at `https://speedtest.home.arpa`, Glances is available at `https://glances.home.arpa`, Uptime Kuma is available at `https://status.home.arpa`, Jellyfin is available at `https://jellyfin.home.arpa`, and Grafana is available at `https://grafana.home.arpa`.

Caddy publishes HTTP on `192.168.178.2:80/tcp` and HTTPS on `192.168.178.2:443/tcp`. HTTPS uses Caddy's internal CA for LAN-only TLS. No public CA, Let's Encrypt, or Internet exposure is involved.

## Monitoring

Homepage remains the HomeLab landing page and overview. Glances provides lightweight live host monitoring and supplies the current host metrics displayed by Homepage. Uptime Kuma provides service availability monitoring, response time monitoring, uptime history, and a local status dashboard.

Grafana and Prometheus provide historical host, storage, container, Intel GPU, reverse proxy, DNS, and gateway metrics. Grafana is the public UI contract at `grafana.home.arpa`; Prometheus is an internal implementation detail on the Docker `proxy` network. node-exporter is an explicit host-monitoring exception: it uses the host network namespace, host PID visibility, and a read-only host root mount so it reports the Ubuntu host's real CPU, memory, filesystem, and network interface metrics. Its filesystem collector excludes pseudo-filesystems, Docker overlay mounts, Ubuntu Snap mounts, and container runtime paths. intel-gpu-exporter reads the i915 performance counters through `/dev/dri` with only `CAP_PERFMON`; it does not use privileged mode, the Docker socket, or host PID visibility. technitium-exporter stays internal and reads Technitium DNS metrics through a dedicated API token stored only in local `.env`.

smartctl-exporter adds physical NVMe and USB/SATA SMART health at internal endpoint `smartctl-exporter:9633`. It automatically discovers drives at startup and uses the exporter defaults: SMART polling every 60 seconds and device rescanning every ten minutes. A read-only bind mount of the live host `/dev` directory and read-access device-cgroup rules intentionally broaden hardware access for USB hotplug and dynamically numbered NVMe controllers. It runs as root with `SYS_RAWIO` and `SYS_ADMIN`, drops other capabilities, and has a read-only container filesystem without host networking, the Docker socket, or privileged mode. Collection is managed by Docker Compose. Prometheus rules use node-exporter device paths to group DAS HDDs and discovered serial/WWN labels to identify disk I/O. Cached SMART readings do not prove physical-read freshness; detailed self-test and kernel-transport monitoring are intentionally absent. Grafana provisions eight storage alerts; notification delivery is deferred. Host smartd and ZFS maintenance are independent of Docker monitoring. No tests are scheduled or modified. See [Storage Monitoring](storage-monitoring.md).

zfs-exporter complements node-exporter at internal endpoint `zfs-exporter:9134` with `tank` pool and filesystem properties. It uses the host OpenZFS binaries in a read-only host-root chroot, `/dev/zfs`, and only `SYS_CHROOT`, `SETUID`, and `SETGID`. Mount propagation is `rslave` so host dataset unmounts reach the container. Monitoring state and Docker remain on the host root filesystem, with no dependency on `tank` mounts or exporter health. Cached responses can remain scrapeable during stalled ZFS queries, so HTTP availability does not prove pool availability or current readings. See [ZFS Metrics](storage-monitoring.md#zfs-metrics).

The storage overview discovers internal NVMe and HDDs on the configured DAS connection
under one Storage group/Drive selector. Its common health panels use native
last-accepted SMART readings, while device-specific panels retain their appropriate
scope. Path-based DAS membership excludes internal and standalone drives from
enclosure aggregates; HDD temperature limits are not applied to NVMe.

## Request Flow

```text
Client
  |
  | DNS query for speedtest.home.arpa
  v
DNS service on HomeLab server
  |
  | returns 192.168.178.2 from *.home.arpa
  v
HomeLab IP: 192.168.178.2
  |
  | HTTP request for speedtest.home.arpa
  v
Caddy reverse proxy
  |
  | Docker network + service name
  v
OpenSpeedTest container
```
