# HomeLab

This repository is the source of truth for a Docker Compose based HomeLab. It is developed and deployed to a home Ubuntu server via Git, and currently runs infrastructure services for the local network.

The configured services are Technitium DNS Server, Caddy, Authentik, Homepage, OpenSpeedTest, Glances, Uptime Kuma, Jellyfin, Prowlarr, Radarr, Sonarr, Grafana, Prometheus, node-exporter, cAdvisor, intel-gpu-exporter, fritz-exporter, technitium-exporter, smartctl-exporter, and zfs-exporter. Technitium provides DNS, Caddy is the local HTTP reverse proxy, Authentik provides local identity, Homepage is the dashboard, OpenSpeedTest provides LAN speed testing, Glances provides lightweight live host monitoring, Uptime Kuma tracks service availability, Jellyfin provides local media streaming, Prowlarr/Radarr/Sonarr provide media management, and the monitoring stack provides historical host, storage, container, Intel GPU, gateway, reverse proxy, and DNS metrics.

## Current Environment

Prowlarr, Radarr, and Sonarr provide media indexer, movie, and series management. Their initial setup registers the existing library without a download client. See [Media Management Setup](docs/media-management.md) for server preparation, authentication, and library import.

| Component | Current value | Notes |
| --- | --- | --- |
| Router | `192.168.178.1` | FritzBox handles routing, NAT, Wi-Fi, and DHCP. |
| HomeLab server | `192.168.178.2` | Assigned by FritzBox DHCP reservation / fixed lease; stable hostname is `homelab-server.home.arpa`. |
| DHCP range | starts at `192.168.178.20` | Keeps infrastructure addresses outside the normal client range. |
| Local domain | `home.arpa` | Local-only domain for HomeLab names. |
| DNS service | Technitium DNS Server | Current implementation of the DNS service contract. |
| HTTP/HTTPS reverse proxy | Caddy 2.11.9 | Routes local web service names such as `dns.home.arpa`. |
| Identity | Authentik | Local identity and application authentication at `auth.home.arpa`. |
| Dashboard | Homepage | Current implementation of `homepage.home.arpa`. |
| Speed test | OpenSpeedTest | Current implementation of `speedtest.home.arpa`. |
| Live monitoring | Glances | Current implementation of `glances.home.arpa`. |
| Availability monitoring | Uptime Kuma | Current implementation of `status.home.arpa`. |
| Media streaming | Jellyfin | Current implementation of `jellyfin.home.arpa`. |
| Media indexer management | Prowlarr | `prowlarr.home.arpa`; initial setup, indexers deferred. |
| Movie library management | Radarr | `radarr.home.arpa`; existing-library import, downloads deferred. |
| Series library management | Sonarr | `sonarr.home.arpa`; existing-library import, downloads deferred. |
| Historical monitoring | Grafana, Prometheus, node-exporter, cAdvisor, intel-gpu-exporter, Caddy metrics, fritz-exporter, technitium-exporter, smartctl-exporter, zfs-exporter | Current implementation of `grafana.home.arpa` and internal metrics storage. |

## Repository Structure

```text
HomeLab/
|-- compose.yaml
|-- .env.example
|-- .gitignore
|-- README.md
|-- docs/
|   |-- architecture.md
|   |-- dns.md
|   |-- image-versioning.md
|   |-- migration-runtime-state.md
|   |-- networking.md
|   |-- operations.md
|   |-- services.md
|   |-- storage-layout.md
|   `-- tls.md
|-- infrastructure/
|   |-- authentik/
|   |   |-- compose.yaml
|   |   `-- README.md
|   |-- caddy/
|   |   |-- Caddyfile
|   |   |-- compose.yaml
|   |   `-- README.md
|   `-- technitium/
|       `-- compose.yaml
`-- applications/
    |-- glances/
    |   |-- compose.yaml
    |   |-- README.md
    |   `-- config/
    |-- uptime-kuma/
    |   |-- compose.yaml
    |   `-- README.md
    |-- jellyfin/
    |   |-- compose.yaml
    |   `-- README.md
    |-- monitoring/
    |   |-- compose.yaml
    |   |-- README.md
    |   `-- config/
    |-- prowlarr/
    |   |-- compose.yaml
    |   `-- README.md
    |-- radarr/
    |   |-- compose.yaml
    |   `-- README.md
    |-- sonarr/
    |   |-- compose.yaml
    |   `-- README.md
    |-- homepage/
    |   |-- compose.yaml
    |   |-- README.md
    |   `-- config/
    `-- openspeedtest/
        |-- compose.yaml
        `-- README.md
```

`infrastructure/` contains platform services such as DNS and the Caddy reverse proxy. `applications/` contains user-facing app stacks. Homepage is the dashboard application, OpenSpeedTest is the speed test application, Glances is the live monitoring application, Uptime Kuma is the availability monitoring application, Jellyfin is the media streaming application, and Monitoring is the historical metrics application stack.

Runtime state is intentionally not committed and does not live inside the Git repository. Service state lives under `${HOMELAB_STATE_DIR}`, which defaults to `/homelab/state`. User storage lives under `${HOMELAB_STORAGE_DIR}`, which defaults to `/homelab/storage`. See [Storage Layout](docs/storage-layout.md).

Homepage configuration lives under `applications/homepage/config/` and is committed to Git. Homepage intentionally contains no committed secrets; authenticated widgets use local `.env` placeholders so API tokens stay out of the repository.

Homepage gets live host metrics from Glances over the internal Docker network. Uptime Kuma monitors service availability and response time. Grafana and Prometheus provide historical host, storage, container, Intel GPU, gateway, reverse proxy, and DNS metrics.

Prometheus scrapes the host-networked node-exporter through the stable
`homelab-server.home.arpa` contract. Compose maps that name to Docker's host
gateway for Prometheus so host metrics do not depend on which upstream DNS
server Docker selects, and no LAN IP is embedded in the monitoring stack.

Caddy provides LAN-only HTTPS using its internal CA. Browsers will warn until the Caddy root CA is trusted on each client device. See [TLS](docs/tls.md).

Authentik provides local identity and application authentication behind Caddy. See [Authentik](infrastructure/authentik/README.md) for administrator setup, MFA, backups, and access recovery.

## Quick Start On The Server

Storage monitoring automatically discovers NVMe and USB/SATA drives; no per-drive `.env` list is required. The collector uses broader read access to host devices for automatic discovery and USB hotplug. See [Storage Metrics](applications/monitoring/README.md#storage-metrics) for deployment, identity, hotplug verification, and caching limitations.

Storage Overview focuses on the internal NVMe SSD and four DAS HDDs through one Storage group/Drive selection. Unmodified smartctl-exporter and node-exporter provide data; Prometheus rules discover drive identities and group DAS HDDs by their USB connection path. Last accepted SMART values may remain cached after failed reads; physical-read freshness, detailed self-tests, and kernel-transport monitoring are not included. Notification delivery is deferred. Host smartd and ZFS maintenance are managed independently. See [Storage Monitoring](docs/storage-monitoring.md) for deployment, validation, maintenance, and rollback.

zfs-exporter complements native node-exporter ZFS metrics with `tank` pool capacity and filesystem usage, compression, and encryption key status. Storage Overview displays these properties alongside native pool state, host-wide ARC, and logical dataset I/O, with explicit caching and missing-data handling. It stays internal at `zfs-exporter:9134`; its collection deadline can return cached data without proving pool availability or freshness. See [ZFS Metrics](docs/storage-monitoring.md#zfs-metrics) for actual coverage and limitations.

The storage dashboard, recording rules, and alert rules are maintained directly as Git-managed configuration.

Before the first deployment of Prowlarr, Radarr, and Sonarr, follow [Media Management Setup](docs/media-management.md). In particular, set `HOMELAB_STORAGE_DIR` to the actual existing library location and create the new config directories with the configured UID/GID. The media bind mounts intentionally reject missing library directories.

Run these commands on the Ubuntu HomeLab server:

```bash
git pull
```

Create a local environment file if it does not exist yet:

```bash
cp .env.example .env
```

Edit `.env` for this deployment. Do not commit `.env`; it may contain local settings and secrets.

```bash
docker compose config --quiet
docker compose up -d
docker compose ps
```

Check recent service logs if needed:

```bash
docker compose logs --tail=100 caddy
docker compose logs --tail=100 technitium
docker compose logs --tail=100 homepage
docker compose logs --tail=100 openspeedtest
docker compose logs --tail=100 glances
docker compose logs --tail=100 uptime-kuma
docker compose logs --tail=100 jellyfin
docker compose logs --tail=100 grafana
docker compose logs --tail=100 prometheus
docker compose logs --tail=100 node-exporter
docker compose logs --tail=100 smartctl-exporter
docker compose logs --tail=100 cadvisor
docker compose logs --tail=100 intel-gpu-exporter
docker compose logs --tail=100 fritz-exporter
docker compose logs --tail=100 technitium-exporter
```

Open the Technitium Web UI through Caddy:

```text
https://dns.home.arpa
```

Open OpenSpeedTest through Caddy:

```text
https://speedtest.home.arpa
```

Open Homepage through Caddy:

```text
https://homepage.home.arpa
```

Open Glances through Caddy:

```text
https://glances.home.arpa
```

Open Uptime Kuma through Caddy:

```text
https://status.home.arpa
```

Open Jellyfin through Caddy:

```text
https://jellyfin.home.arpa
```

Open Grafana through Caddy:

```text
https://grafana.home.arpa
```

The Technitium Web UI is accessed through Caddy, not directly at `http://192.168.178.2:5380`. DNS protocol traffic goes directly to Technitium on `192.168.178.2:53/tcp` and `192.168.178.2:53/udp`.

Caddy publishes HTTP on port `80` and HTTPS on port `443`. HTTPS is preferred for HomeLab web services. TLS uses Caddy's internal CA, not Let's Encrypt.

## Validation

DNS tests:

```bash
nslookup dns.home.arpa 192.168.178.2
nslookup router.home.arpa 192.168.178.2
nslookup homelab-server.home.arpa 192.168.178.2
nslookup homepage.home.arpa
nslookup speedtest.home.arpa
nslookup glances.home.arpa
nslookup status.home.arpa
nslookup jellyfin.home.arpa
nslookup grafana.home.arpa
```

HTTPS tests from a Mac or LAN client before trusting the Caddy root CA:

```bash
curl -k -I https://dns.home.arpa
curl -k -I https://homepage.home.arpa
curl -k -I https://speedtest.home.arpa
curl -k -I https://glances.home.arpa
curl -k -I https://status.home.arpa
curl -k -I https://jellyfin.home.arpa
curl -k -I https://grafana.home.arpa
```

After trusting the Caddy root CA:

```bash
curl -I https://homepage.home.arpa
```

Expected result: `dns.home.arpa`, `homepage.home.arpa`, `speedtest.home.arpa`, `glances.home.arpa`, `status.home.arpa`, `jellyfin.home.arpa`, and `grafana.home.arpa` resolve to `192.168.178.2`, Caddy answers on port `443`, and the Web UIs are reachable through Caddy.

## Documentation

- [Architecture](docs/architecture.md)
- [Networking](docs/networking.md)
- [DNS](docs/dns.md)
- [Image Versioning](docs/image-versioning.md)
- [Operations](docs/operations.md)
- [Services](docs/services.md)
- [Storage Layout](docs/storage-layout.md)
- [Media Management Setup](docs/media-management.md)
- [Runtime State Migration](docs/migration-runtime-state.md)
- [TLS](docs/tls.md)
- [Tools And State Backup](tools/README.md)

## Local Configuration

Deployment-specific settings live in `.env`, which is ignored by Git. Start from [.env.example](.env.example), set a real `DNS_SERVER_ADMIN_PASSWORD` locally, and keep passwords or API tokens out of the repository.

The current expected values are:

```env
FRITZBOX_ROUTER_IP=192.168.178.1
HOMELAB_SERVER_IP=192.168.178.2
LOCAL_DOMAIN=home.arpa
HOMELAB_STATE_DIR=/homelab/state
HOMELAB_STORAGE_DIR=/homelab/storage
HOMELAB_UID=1000
HOMELAB_GID=1000
JELLYFIN_VIDEO_GID=44
JELLYFIN_RENDER_GID=109
GRAFANA_ADMIN_PASSWORD=change-me
FRITZ_EXPORTER_USERNAME=
FRITZ_EXPORTER_PASSWORD=
```
