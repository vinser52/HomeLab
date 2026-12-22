# DNS

The local DNS domain is `home.arpa`. The current DNS service implementation is Technitium DNS Server, but the architecture treats DNS as a contract so another service, such as AdGuard Home, could replace it later.

## Why `home.arpa`

`home.arpa` is intended for non-unique residential home networks. It is preferred over informal names such as `.home` or `.lan` because those names are not reserved in the same way and can conflict with real or future DNS usage.

## DNS Service Contract

| Name | Type | Value | Purpose |
| --- | --- | --- | --- |
| `router.home.arpa` | `A` | `192.168.178.1` | Stable name for the FritzBox. |
| `homelab-server.home.arpa` | `A` | `192.168.178.2` | Stable name for the HomeLab server. |
| `*.home.arpa` | `A` | `192.168.178.2` | Routes future service names to the HomeLab server. |

`dns.home.arpa` does not need a dedicated `A` record because it is covered by `*.home.arpa`. Caddy routes HTTP requests for `dns.home.arpa` to the Technitium Web UI.

DNS protocol traffic itself still goes directly to the DNS service on TCP/UDP port `53`. It cannot be routed through Caddy. Only the Technitium Web UI and other HTTP/HTTPS services belong behind Caddy.

## Technitium Setup Notes

In Technitium, create a primary zone:

```text
home.arpa
```

Add these records:

| Name | Type | Value |
| --- | --- | --- |
| `router` | `A` | `192.168.178.1` |
| `homelab-server` | `A` | `192.168.178.2` |
| `*` | `A` | `192.168.178.2` |

## FritzBox DNS Decision

Two FritzBox DNS approaches were tested.

| Scenario | Setup | Result | Decision |
| --- | --- | --- | --- |
| 1 | FritzBox DHCP announces `192.168.178.2` as local DNS. | `google.com` worked and `test.home.arpa` worked. When Technitium stopped, public DNS continued on macOS via FritzBox IPv6 DNS fallback, but `home.arpa` failed. | Used. |
| 2 | Clients used FritzBox as DNS; FritzBox used Technitium as upstream DNS. | `google.com` worked, but `test.home.arpa` returned `NXDOMAIN`. | Not used. |

The macOS fallback observed in scenario 1 should not be treated as guaranteed behavior for every client. If the DNS service is stopped, expect `home.arpa` names to stop resolving.

## Test Commands

Run these from a client or from the server:

```bash
nslookup google.com 192.168.178.2
nslookup router.home.arpa 192.168.178.2
nslookup homelab-server.home.arpa 192.168.178.2
nslookup dns.home.arpa 192.168.178.2
nslookup jellyfin.home.arpa 192.168.178.2
dig @192.168.178.2 +short jellyfin.home.arpa
```

Expected results:

| Query | Expected answer |
| --- | --- |
| `google.com` | Public DNS answer. |
| `router.home.arpa` | `192.168.178.1` |
| `homelab-server.home.arpa` | `192.168.178.2` |
| `dns.home.arpa` | `192.168.178.2`, resolved through the `*.home.arpa` wildcard record. |
| `jellyfin.home.arpa` | `192.168.178.2`, resolved through the `*.home.arpa` wildcard record. |

## Technitium Web UI

The Technitium Web UI is available through Caddy:

```text
https://dns.home.arpa
```

Access the Technitium Web UI through Caddy over LAN-only HTTPS using Caddy's internal CA, not directly at `http://192.168.178.2:5380`.

### Web UI Authentication

Technitium supports both local passwords and Authentik OIDC. The Authentik
application admits only `technitium-admins`. Technitium maps that group to
`Administrators`, which grants full control including users and SSO settings.
The first login creates an SSO account, normally named after the user's email.
Group membership syncs at login. To revoke access immediately, remove the
Authentik membership and terminate the user's active Technitium sessions.

Caddy forwards the public host and scheme, sets `X-Real-IP` to the client IP
and removes `X-Forwarded-Prefix` because the console runs at the site root.
Technitium must trust Caddy under **Settings > Web Service > Reverse Proxy
Addresses** to build the HTTPS callback. DNS queries and monitoring API tokens
work independently of OIDC.

### Authentik Setup

1. Follow [Group Setup](../infrastructure/authentik/README.md#group-setup) to
   create `technitium-admins` and add the personal administrator account.
2. Under **Applications > Applications > New Application**, create an
   application with a new OAuth2/OpenID Connect provider.

   | Setting | Value |
   | --- | --- |
   | Name / slug | `Technitium DNS` / `technitium` |
   | Launch URL | `https://dns.home.arpa` |
   | Policy engine mode | Any |
   | Client type / grant types | Confidential / Authorization Code only |
   | Authentication flow | Brand default (`default-authentication-flow`) |
   | Authorization flow | `default-provider-authorization-explicit-consent` |
   | Invalidation flow | `default-provider-invalidation-flow` |
   | Redirect URI | Strict, Authorization, `https://dns.home.arpa/sso/callback` |
   | Signing key / encryption key | Existing Authentik signing key / leave encryption unset |
   | Scope mappings | `openid`, `profile` (includes `groups`), `email` |
   | Include claims in id_token | Enabled |
   | Issuer mode | Per provider, based on the application slug |

3. Bind only the group `technitium-admins` to the application. Keep the
   binding enabled and **Negate Result** off. An empty binding list permits
   all users. The mapped-user check in Technitium only restricts new accounts.
4. Save the provider credentials in the server's private `.env` as
   `TECHNITIUM_OIDC_CLIENT_ID` and `TECHNITIUM_OIDC_CLIENT_SECRET`.

### Technitium OIDC Setup

Prepare the [shared Caddy CA](tls.md#container-ca-trust) and verify local
`admin` access before enabling SSO. Restrict the host directory
`${HOMELAB_STATE_DIR}/technitium/config` to its owner (mode `0700`).
It contains `auth.config`, which stores the client secret. Protect backups
and the server's `.env` as well.

[Compose](../infrastructure/technitium/compose.yaml) passes `DNS_SERVER_SSO_*`
when creating a new `auth.config`. Missing client credentials leave SSO
unavailable without blocking DNS startup. On an existing installation,
changing the environment or recreating the container does not update SSO.
Keep the Web UI and Compose settings in sync, including during secret rotation.
Preserve `auth.config` to retain local accounts and API tokens.

1. Sign in locally at `https://dns.home.arpa` and open
   **Administration > Single Sign-On (SSO)**.
2. Enable SSO and set **Authority (Issuer)** to
   `https://auth.home.arpa/application/o/technitium/`. Enter the same
   **Client ID** and **Client Secret** as in `.env`. Leave **Metadata Address**
   empty for automatic discovery. Use one scope per row (`openid`, `profile`, `email`).
3. Enable **Allow New User Sign Up** and **Allow Sign Up Only For Mapped Users**.
   Add one **Group Map** row with remote group `technitium-admins` and local
   group `Administrators`. Click **Save Config**.
4. In a private window, verify SSO and full administrator access. Check in
   separate sessions that Authentik denies `akadmin` and that the local
   Technitium `admin` password still works. Verify DNS over UDP and TCP,
   the Homepage widget and `technitium_up` in Prometheus.

### Emergency Access

Keep the local Technitium `admin` password available independently of Authentik.
If Authentik is down, use the local login form. If DNS resolution or Caddy
fails, connect by server IP and tunnel to the running container from the client.
Look up its Docker IP each time because it can change after recreation.

```bash
read -r -p 'SSH login (username@server-ip): ' server
dns_ip=$(ssh "$server" "docker inspect -f '{{(index .NetworkSettings.Networks \"proxy\").IPAddress}}' technitium-dns")
if [ -n "$dns_ip" ]; then
  ssh -N -o ExitOnForwardFailure=yes -L "127.0.0.1:15380:$dns_ip:5380" "$server"
fi
```

Open `http://127.0.0.1:15380/` and sign in locally. Close the tunnel with
Ctrl+C. If the container is down, use SSH by IP to restore Technitium first.

## Homepage Widget Token

Homepage can show Technitium DNS statistics on the `dns.home.arpa` card using Technitium's HTTP API.

Create a dedicated Technitium monitoring user and generate an API token for that user instead of reusing the main administrator account. Store the token only in local `.env` as `TECHNITIUM_API_TOKEN`. Compose passes that token into Homepage using the variable name expected by the Homepage widget.

This keeps Homepage configuration committed to Git while keeping credentials local to the deployment.

## `fritz.box`

`fritz.box` may not resolve through Technitium unless a specific record or forwarder is added. Prefer `router.home.arpa` as the stable local router name in HomeLab documentation and scripts.
