# Operations

This document covers the normal workflow for deploying and operating the HomeLab from Git.

## Deployment Workflow

Development happens on the MacBook. Runtime happens on the Ubuntu HomeLab server.

Normal flow:

1. Edit documentation or compose files on the MacBook.
2. Commit and push changes to Git.
3. SSH into the Ubuntu HomeLab server.
4. Pull the latest repository state.
5. Validate Docker Compose.
6. Apply the stack.

```bash
git pull
docker compose config --quiet
docker compose up -d
docker compose ps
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
docker compose logs --tail=100 cadvisor
docker compose logs --tail=100 intel-gpu-exporter
docker compose logs --tail=100 fritz-exporter
```

Git is the source of truth for intended configuration. Runtime data and local secrets stay outside Git.

## Caddy Upgrade

Caddy is pinned to `2.11.9`, replacing `2.11.4`. Review the intervening
[release notes](https://github.com/caddyserver/caddy/releases) before deployment.
The current Caddyfile needs no migration for this update. The upgrade includes
reverse proxy security fixes relevant to the shared HTTP entrypoint and future
forward authentication.

Version `2.11.6` introduced a default request-header limit of 16 KiB, one-minute
idle body-read/write timeouts, and stricter configuration validation. These are
behavior changes even within the same minor version. Check application login,
WebSocket connections, and Jellyfin playback after upgrading; adjust limits only
if an actual application requires it.

Run the following from the repository root on the Ubuntu server after the
upgrade commit has been pushed. Before starting, ensure a recoverable backup of
the Caddy state exists, including its internal CA. Keep the existing `/data` and
`/config` bind mounts so clients retain their trusted CA.

Record the current version and root certificate checksum before the update:

```bash
docker compose exec -T caddy caddy version
docker compose exec -T caddy sha256sum /data/caddy/pki/authorities/local/root.crt
git pull --ff-only
docker compose config --quiet
docker compose pull caddy
docker compose run --rm --no-deps caddy caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile
docker compose up -d --no-deps caddy
docker compose exec -T caddy caddy version
docker compose exec -T caddy sha256sum /data/caddy/pki/authorities/local/root.crt
docker compose ps caddy
docker compose logs --tail=100 caddy
```

The reported version should be `v2.11.9` and the certificate checksum should be
unchanged. Caddy's admin API is disabled, so the image update recreates its
container rather than using `caddy reload`. Expect a brief interruption of web
requests and existing connections; `--no-deps` keeps other services running.

From a LAN client that trusts the Caddy CA, compare these responses with the
pre-upgrade responses. Login redirects and application authentication responses
can be expected; proxy errors such as `502` or `503` require investigation.

```bash
for service in dns homepage speedtest glances status grafana jellyfin prowlarr radarr sonarr; do
  curl --silent --show-error --output /dev/null --write-out "${service}: %{http_code}\n" "https://${service}.home.arpa"
done
curl --silent --show-error --output /dev/null --write-out 'jellyfin-tv: %{http_code}\n' http://jellyfin-tv.home.arpa
```

After the next Prometheus scrape, verify `up{job="caddy"}` returns `1` using the
monitoring commands below. Also confirm that the Reverse Proxy Overview dashboard
continues receiving metrics.

For rollback, revert the upgrade commit in Git, push it, and pull it on the
server. Confirm the Caddy image is pinned to `2.11.4`, then repeat the Compose
validation, Caddy validation, and Caddy-only pull/up commands above. Keep the
existing Caddy state and CA; do not remove state directories or run
`docker compose down` as part of this upgrade or rollback.

## Storage Monitoring

The `Storage Overview` dashboard uses smartctl-exporter for physical drive health and node-exporter for filesystems and disk I/O. Follow [Storage Metrics](../applications/monitoring/README.md#storage-metrics) for deployment and validation, and compare the discovered models and readings with host SMART reports. Drive discovery/grouping and expected group counts are configured in Prometheus recording rules.

USB additions and removals should be discovered during the default ten-minute rescan cycle without a container restart. Never physically test hotplug during acceptance tests or active workloads. Storage Overview discovers internal NVMe and HDDs on the DAS USB connection path. Serials and WWNs come from runtime metrics. Expected counts are four DAS HDDs and at least one internal NVMe namespace; moving the DAS to another host port requires checking the path selector. Group counts and I/O use native node-exporter inventory; health and temperatures use native SMART metrics. Cached values, including the smartctl exit code, do not prove current SMART access. Use exporter logs and host smartd warnings for diagnosis. See [Storage Monitoring](storage-monitoring.md) for deployment, alert evaluation, and rollback. Notification delivery remains deferred. SMART test schedules and ZFS maintenance belong to the host and are not changed by monitoring deployment.

## Useful Commands

For the initial Prowlarr, Radarr, and Sonarr rollout, use [Media Management Setup](media-management.md). It includes directory preparation, deployment, Caddy activation, authentication, and in-place library import. Download clients and download paths are deferred.

| Command | Purpose |
| --- | --- |
| `docker compose config --quiet` | Validate the full Compose configuration without printing interpolated secrets. |
| `docker compose up -d` | Create or update services in the background. |
| `docker compose ps` | Show service status and published ports. |
| `docker compose logs --tail=100 <service>` | Show recent logs for one service. |
| `docker compose stop <service>` | Stop one service without removing containers or data. |
| `docker compose start <service>` | Start one stopped service. |
| `docker compose down` | Stop and remove Compose-managed containers and networks. |

Example:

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
docker compose logs --tail=100 cadvisor
docker compose logs --tail=100 intel-gpu-exporter
docker compose logs --tail=100 fritz-exporter
```

## Validation

After deployment, validate DNS and HTTPS routing from a Mac or LAN client.

Monitoring state directories should be writable by the configured HomeLab service user before first start on the Ubuntu HomeLab server:

```bash
set -a
. ./.env
set +a
sudo install -d -o "${HOMELAB_UID:-1000}" -g "${HOMELAB_GID:-1000}" "${HOMELAB_STATE_DIR:-/homelab/state}/grafana/data"
sudo install -d -o "${HOMELAB_UID:-1000}" -g "${HOMELAB_GID:-1000}" "${HOMELAB_STATE_DIR:-/homelab/state}/prometheus/data"
```

If Grafana logs `GF_PATHS_DATA='/var/lib/grafana' is not writable` or Prometheus logs `open /prometheus/queries.active: permission denied`, Docker likely created the bind directories as `root`. Fix ownership and restart the monitoring services:

```bash
set -a
. ./.env
set +a
sudo chown -R "${HOMELAB_UID:-1000}:${HOMELAB_GID:-1000}" "${HOMELAB_STATE_DIR:-/homelab/state}/grafana/data"
sudo chown -R "${HOMELAB_UID:-1000}:${HOMELAB_GID:-1000}" "${HOMELAB_STATE_DIR:-/homelab/state}/prometheus/data"
docker compose up -d grafana prometheus
```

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

HTTPS tests before trusting the Caddy root CA:

```bash
curl -k -I https://homepage.home.arpa
curl -k -I https://dns.home.arpa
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

Expected result: `dns.home.arpa`, `homepage.home.arpa`, `speedtest.home.arpa`, `glances.home.arpa`, `status.home.arpa`, `jellyfin.home.arpa`, and `grafana.home.arpa` resolve to `192.168.178.2`, Caddy answers on port `443`, and the Technitium Web UI, Homepage UI, OpenSpeedTest UI, Glances UI, Uptime Kuma UI, Jellyfin UI, and Grafana UI are reachable through Caddy.

The Technitium Web UI is exposed only inside Docker and published through Caddy, not directly at `http://192.168.178.2:5380`.

OpenSpeedTest should be accessed through `https://speedtest.home.arpa`. It does not publish an HTTP port directly to the LAN.

Homepage should be accessed through `https://homepage.home.arpa`. It does not publish an HTTP port directly to the LAN. Its committed configuration lives under `applications/homepage/config/` and intentionally contains no secrets.

Glances should be accessed through `https://glances.home.arpa`. It does not publish an HTTP port directly to the LAN. Homepage reads live host metrics from Glances over the internal Docker network.

Uptime Kuma should be accessed through `https://status.home.arpa`. It does not publish an HTTP port directly to the LAN. Its monitor configuration and uptime history live under `${HOMELAB_STATE_DIR}/uptime-kuma/data`.

Jellyfin should be accessed through `https://jellyfin.home.arpa`. It does not publish port `8096` directly to the LAN. Its runtime state lives under `${HOMELAB_STATE_DIR}/jellyfin/config` and `${HOMELAB_STATE_DIR}/jellyfin/cache`, while media stays under `${HOMELAB_STORAGE_DIR}/media`.

Grafana should be accessed through `https://grafana.home.arpa`. It does not publish port `3000` directly to the LAN. Prometheus and node-exporter are internal-only services and do not publish ports directly to the LAN. Grafana runtime state lives under `${HOMELAB_STATE_DIR}/grafana/data`; Prometheus metrics data lives under `${HOMELAB_STATE_DIR}/prometheus/data`.

node-exporter uses host networking to observe the Ubuntu host's physical
interfaces. Prometheus scrapes it through `homelab-server.home.arpa`, with an
explicit Compose `host-gateway` mapping so the stable hostname works even when
Docker's upstream DNS servers do not all serve the local `home.arpa` zone.

Monitoring runtime checks should be run on the Ubuntu HomeLab server, not on the MacBook:

```bash
docker compose up -d --force-recreate caddy
docker compose up -d --force-recreate prometheus
docker compose exec prometheus promtool query instant http://localhost:9090 'up{job="node-exporter"}'
docker compose exec prometheus promtool query instant http://localhost:9090 'up{job="cadvisor"}'
docker compose exec prometheus promtool query instant http://localhost:9090 'up{job="intel-gpu-exporter"}'
docker compose exec prometheus promtool query instant http://localhost:9090 'gpumon_engine_usage{job="intel-gpu-exporter",attrib="busy"}'
docker compose exec prometheus promtool query instant http://localhost:9090 'up{job="caddy"}'
docker compose exec prometheus promtool query instant http://localhost:9090 'up{job="technitium-exporter"}'
docker compose exec prometheus promtool query instant http://localhost:9090 'technitium_up'
docker compose exec prometheus promtool query instant http://localhost:9090 'up{job="fritz-exporter"}'
docker compose exec prometheus promtool query instant http://localhost:9090 'fritz_wan_data_bytes_total'
```

In Grafana, confirm that the Prometheus datasource is healthy and that the `Host Metrics Overview` dashboard shows host CPU, memory, filesystem, load, and network metrics. The `up{job="node-exporter"}` query should return `1`; filesystem metrics should not be dominated by `overlay`, `/proc`, `/sys`, `/dev`, Ubuntu Snap mounts, or Docker runtime paths; and network panels should focus on physical host interfaces rather than `lo`, Docker bridges, or `veth` devices. node-exporter uses host networking intentionally so network panels reflect the Ubuntu host instead of the node-exporter container.

Also confirm that the `Container Metrics Overview` dashboard shows per-container CPU, memory, network, filesystem usage, and filesystem I/O.

Also confirm that the `Intel GPU Overview` dashboard shows engine utilization
and actual/requested frequency. Power and integrated memory bandwidth panels
may be empty when those PMU counters are not exposed by the Intel GPU or kernel.
The `up{job="intel-gpu-exporter"}` query should return `1`, and
`gpumon_engine_usage{attrib="busy"}` should return one or more GPU engine
series.

Also confirm that the `Reverse Proxy Overview` dashboard shows Caddy request rate, response status, request duration, requests in flight, and Caddy process CPU and memory usage.

Also confirm that the `DNS Server Overview` dashboard shows Technitium API health, realtime query rate, cache/block ratios, zones, query types, protocols, and top clients/domains. `up{job="technitium-exporter"}` only proves Prometheus can scrape the exporter; `technitium_up` confirms that the exporter can authenticate to Technitium and read the API.

Also confirm that the `Network Gateway Overview` dashboard shows FritzBox WAN link state, current WAN download and upload speed, WAN capacity, traffic accounting, router uptime, Wi-Fi channels, and Wi-Fi client metrics. The hourly traffic panel needs about one hour of FritzBox samples, the 24-hour traffic panel needs about one day, and the 30-day traffic panel needs about one month before those panels are meaningful.

For FritzBox validation, `up{job="fritz-exporter"}` only proves the exporter endpoint is scrapeable. If fritz-exporter logs `Action Not Authorized`, the FritzBox user authenticated but lacks rights for the TR-064 calls; expand the dedicated monitoring user's local FritzBox rights, restart fritz-exporter, and confirm that `fritz_wan_data_bytes_total` returns data.

Also confirm that the `Monitoring Health` dashboard shows Prometheus, node-exporter, cAdvisor, intel-gpu-exporter, Caddy, technitium-exporter, and fritz-exporter target health, scrape duration, scraped samples, active series, Prometheus DB size, and Prometheus process CPU and memory usage.

See [TLS](tls.md) for Caddy root CA trust setup.

## `.env` Handling

`.env` is local to each deployment and is ignored by Git. Create it from `.env.example` when needed:

```bash
cp .env.example .env
chmod 600 .env
```

Rules:

| Rule | Reason |
| --- | --- |
| Do not commit `.env`. | It may contain passwords, tokens, or deployment-specific values. |
| Do not commit real passwords or API tokens. | Git history is hard to clean safely. |
| Keep `.env` readable only by the owner where practical. | Limits accidental local exposure. |
| Update `.env.example` only with safe defaults or placeholder values. | Keeps onboarding easy without leaking secrets. |

For the current HomeLab stage, a protected `.env` file is acceptable. If secret handling becomes more complex, consider Docker secrets, SOPS with age, or Vault-like tools.

`.env` also defines host-specific base paths:

```env
HOMELAB_STATE_DIR=/homelab/state
HOMELAB_STORAGE_DIR=/homelab/storage
```

## Runtime Data

Runtime data is intentionally outside the Git repository. Service state lives under `${HOMELAB_STATE_DIR}`.

Technitium stores configuration and logs under:

```text
${HOMELAB_STATE_DIR}/technitium/config
${HOMELAB_STATE_DIR}/technitium/logs
```

Caddy stores runtime state under:

```text
${HOMELAB_STATE_DIR}/caddy/data
${HOMELAB_STATE_DIR}/caddy/config
```

Caddy also stores internal CA certificates and keys under `${HOMELAB_STATE_DIR}/caddy/data`. Do not commit this material to Git.

Uptime Kuma stores monitor configuration and uptime history under:

```text
${HOMELAB_STATE_DIR}/uptime-kuma/data
```

Jellyfin stores application state under:

```text
${HOMELAB_STATE_DIR}/jellyfin/config
${HOMELAB_STATE_DIR}/jellyfin/cache
```

Grafana and Prometheus store state under:

```text
${HOMELAB_STATE_DIR}/grafana/data
${HOMELAB_STATE_DIR}/prometheus/data
```

User storage belongs under `${HOMELAB_STORAGE_DIR}` and is separate from service state. See [Storage Layout](storage-layout.md) and [Runtime State Migration](migration-runtime-state.md).

Back up runtime data before destructive maintenance once the DNS service becomes important for daily use.

## Technitium Reset For Early Testing Only

During early experiments, it can be useful to wipe Technitium and start fresh:

```bash
docker compose down
sudo rm -rf "${HOMELAB_STATE_DIR:-/homelab/state}/technitium"
docker compose up -d
```

This deletes DNS configuration, zones, records, and logs. Do not use this reset procedure after the DNS service becomes production-like unless you have a backup and intentionally want to rebuild it.
