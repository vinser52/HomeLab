# Uptime Kuma

Uptime Kuma provides service availability monitoring for the HomeLab.

Public URL:

```text
https://status.home.arpa
```

The container does not publish HTTP ports directly to the LAN. Caddy reaches it over Docker networking at:

```text
uptime-kuma:3001
```

Uptime Kuma complements the other monitoring tools:

- Homepage is the HomeLab landing page.
- Glances provides live host metrics.
- Uptime Kuma tracks service availability, response time, uptime history, and status.
- Prometheus collects historical metrics. Grafana provides dashboards and alerting.

## Data

Persistent data lives in:

```text
${HOMELAB_STATE_DIR}/uptime-kuma/data
```

This directory contains Uptime Kuma configuration, monitor definitions, uptime history, and status data. It is intentionally ignored by Git because it is runtime state.

## Initial Monitoring Plan

After deployment, create simple HTTP monitors manually in the Uptime Kuma UI:

| Monitor | URL |
| --- | --- |
| Homepage | `http://homepage:3000/api/healthcheck` |
| DNS Web UI | `https://dns.home.arpa` |
| OpenSpeedTest | `https://speedtest.home.arpa` |
| Glances | `https://glances.home.arpa` |
| Immich | `https://immich.home.arpa/api/server/ping` |

For Immich use an HTTP keyword monitor with GET, status 200 and keyword `pong`.
Uptime Kuma uses the [shared Caddy CA](../../docs/tls.md#container-ca-trust)
to verify HTTPS. This monitor checks API availability through Caddy.

Keep monitoring internal. Leave notifications and public status pages disabled.

The Homepage monitor uses an unauthenticated GET over the Docker `proxy` network.
Expect HTTP 200 and `up`. This checks Homepage independently of Caddy and OIDC.
Docker socket access is intentionally not enabled.
