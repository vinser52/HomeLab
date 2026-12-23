# Homepage

Homepage is the landing page of the HomeLab.

Public URL:

```text
https://homepage.home.arpa
```

The container does not publish HTTP ports directly to the LAN. Caddy reaches it over Docker networking at:

```text
homepage:3000
```

`HOMEPAGE_ALLOWED_HOSTS` allows `homepage.home.arpa` for requests through Caddy and
`homepage:3000` for Uptime Kuma's internal HTTP monitor.

Configuration is stored as YAML in `applications/homepage/config/` and committed to Git.

Service cards in `services.yaml` use explicit icon names so the HomeLab landing page stays visually scannable without changing any public service contracts.

Homepage intentionally contains no committed secrets. Authenticated widgets use `.env` placeholders so tokens stay local to the deployment.

## Authentication

Homepage shows a sign-in button for Authentik and uses OpenID Connect with
PKCE. The Authentik application binding restricts sign-in to
`homelab-users`. There is no local password fallback when OIDC is configured.
Homepage keeps its own session, so removing group membership can block a new
login while an existing session remains valid.

All members see the same dashboard and widget data. Widgets use shared service
credentials. Access to each linked application is governed separately.

## OIDC Setup

1. Configure [group membership](../../infrastructure/authentik/README.md#group-setup)
   and verify the [shared Caddy CA](../../docs/tls.md#container-ca-trust) is
   available at `${HOMELAB_STATE_DIR}/trust/caddy-root.crt`.
2. In Authentik, open **Applications > Applications > New Application** and
   create an application with a new provider using these settings.

   | Setting | Value |
   | --- | --- |
   | Name / slug | `Homepage` / `homepage` |
   | Launch URL | `https://homepage.home.arpa` |
   | Policy engine mode | Any |
   | Provider / client type | OAuth2/OpenID Connect / Confidential |
   | Grant Types | Authorization Code only |
   | Authentication flow | `default-authentication-flow` |
   | Authorization flow | `default-provider-authorization-explicit-consent` |
   | Invalidation flow | `default-provider-invalidation-flow` |
   | Redirect URI | Strict, Authorization, `https://homepage.home.arpa/api/auth/callback/homepage-oidc` |
   | Signing Key / Encryption Key | Existing Authentik signing key / leave encryption unset |
   | Scopes | `openid`, `profile`, `email` |
   | Include claims in id_token | Enabled |
   | Issuer mode | Per provider, based on the application slug |

3. On the bindings step, bind only the **Group** `homelab-users`. Verify the
   binding is enabled. An empty binding list allows every Authentik user.
4. Save the provider's Client ID and Client Secret as `HOMEPAGE_OIDC_CLIENT_ID`
   and `HOMEPAGE_OIDC_CLIENT_SECRET` in the server's local `.env`. Generate
   `HOMEPAGE_AUTH_SECRET` once with `openssl rand -hex 32` for Homepage sessions.
   Keep all three values separate from the Authentik widget token. Compose
   requires all three values when loading the project.
5. In Uptime Kuma, set the Homepage HTTP monitor to GET
   `http://homepage:3000/api/healthcheck`. The endpoint returns `up` without
   a session and avoids monitoring the login page.

## Authentication Checks

After recreating Homepage, check that a private window reaches the sign-in
page. Without a session, `/api/services/proxy` should redirect to `/auth/signin`
(HTTP 307) without returning widget data. Check the first response before
following redirects.
Verify that a member of `homelab-users` can sign in and see widget data.
In a separate session, verify that Authentik denies access to `akadmin`.
Check that Uptime Kuma reports **Up**.

See [Homepage authentication](https://gethomepage.dev/installation/#security-authentication).

## Widgets

Enabled widgets:

- Glances: CPU, memory, disk usage, and uptime from the Glances API.
- Technitium: DNS query and cache statistics from the Technitium API.
- Authentik: user count, successful and failed logins, and application authorizations over the last 24 hours.
- Immich: server-wide user, photo and video counts and storage usage.
- Jellyfin: movie, series, and episode counts, plus current playback sessions.
- Radarr and Sonarr: library counts, wanted items, and download queue counts.
- Prowlarr: indexer query, grab, and failure counts.
- Date & Time.

Homepage gets live host metrics from Glances at `http://glances:61208` over the shared Docker `proxy` network. The standalone Glances UI provides deeper live details such as network throughput and load average.

The Uptime Kuma card uses Homepage's built-in Uptime Kuma widget. Homepage connects to Uptime Kuma over Docker networking at:

```text
http://uptime-kuma:3001
```

The card opens the user-facing Uptime Kuma UI at:

```text
https://status.home.arpa
```

The widget does not use an API key. It reads from a Uptime Kuma status page identified by `HOMEPAGE_VAR_UPTIME_KUMA_STATUS_SLUG`, which defaults to `homelab`.

The DNS card uses Homepage's built-in Technitium widget. Homepage connects to Technitium over Docker networking at:

```text
http://technitium:5380
```

The widget uses the shared `TECHNITIUM_API_TOKEN` from `.env`. Compose passes it into Homepage as the widget-specific `HOMEPAGE_VAR_TECHNITIUM_API_KEY` container variable. Leave the token out of Git.

The Authentik card uses the built-in Authentik widget with `version: 2` and
connects to `http://authentik-server:9000` over Docker networking. Its API token
belongs to a dedicated service account with read-only permissions. Compose passes
`AUTHENTIK_API_TOKEN` from `.env` as `HOMEPAGE_VAR_AUTHENTIK_API_KEY`; the token
must not be stored in `services.yaml` or Git.

To configure the Authentik widget credentials in the Authentik Admin interface:

1. Under **Directory > Users**, create a **Service Account** named `homepage`.
   A generated app password is not the API token required by this widget.
2. Under **Directory > Roles**, create `homepage-authentik-readonly`.
3. Open that role's **Permissions > Assigned global permissions** and assign
   only **authentik Core > Can view User** and **authentik Events > Can view Event**.
4. On the role's **Users** tab, use **Add Existing User** to assign `homepage`.
5. Under **Directory > Tokens and App passwords**, create a token with identifier
   `homepage-widget`, user `homepage`, and intent **API Token**. Clear **Expiring**
   for a persistent widget credential, or arrange to replace the configured value
   when the token rotates or expires.
6. Copy the token's key into `AUTHENTIK_API_TOKEN` in the server's local `.env`.
   Recreate Homepage after changing its environment; restarting it does not load
   updated environment values.

Manual setup after deployment:

1. Open `https://status.home.arpa`.
2. Create the simple HTTP monitors for the HomeLab services.
3. Create a local status page with slug `homelab`, or set `HOMEPAGE_VAR_UPTIME_KUMA_STATUS_SLUG` in `.env` to match your chosen slug.
4. Add the monitors to that status page.
5. Open `https://dns.home.arpa`.
6. Create a dedicated Technitium user for Homepage with the minimum dashboard permissions needed for read-only statistics.
7. Generate an API token for that user and set `TECHNITIUM_API_TOKEN` in `.env`.

Do not configure notifications or public/external status publishing yet.

Homepage receives disk metrics from Glances and does not mount the host filesystem.

Docker socket access is intentionally not enabled. Docker integration can be added later if there is a real operational need.

## Immich Widget

The [Immich widget](https://gethomepage.dev/widgets/services/immich/) uses
`version: 2` and connects to `http://immich-server:2283` over the shared
`proxy` network. The card displays server totals. The API response sent to
each signed-in Homepage user also includes names and usage statistics for
individual Immich users.

1. Sign in to [Immich](https://immich.home.arpa) as an administrator. Under
   **Account Settings > API Keys**, create a dedicated key named `homepage`
   with only the `server.statistics` permission.
2. Store the key as `IMMICH_HOMEPAGE_API_KEY` in the Ubuntu server's local
   `.env`. Compose passes it to Homepage as `HOMEPAGE_VAR_IMMICH_API_KEY`.
3. From the repository root on the Ubuntu server, run
   `docker compose up -d --no-deps homepage` to load the key. Verify all four
   totals on the Immich card in [Homepage](https://homepage.home.arpa).

## Jellyfin Widget

The Jellyfin card connects to `http://jellyfin:8096` over the shared Docker
`proxy` network. It uses widget `version: 2` for the pinned Jellyfin 12.4 image.
Library counts and current playback sessions are enabled; playback controls are
disabled so the landing page only displays information.

To configure the widget:

1. Open `https://jellyfin.home.arpa` as a Jellyfin administrator.
2. Under **Dashboard > Advanced > API Keys**, create a dedicated key named
   `homepage`.
3. Store its value as `JELLYFIN_API_KEY` in the Ubuntu server's local `.env`.
   Compose passes it to Homepage as `HOMEPAGE_VAR_JELLYFIN_API_KEY`. Keep the
   value out of Git and `services.yaml`.
4. From the repository root on the Ubuntu server, validate and recreate Homepage
   to load the updated environment:

   ```bash
   docker compose config --quiet
   docker compose up -d --no-deps homepage
   ```

5. Open `https://homepage.home.arpa` and confirm library counts appear on the
   Jellyfin card. Start playback to verify the current-session display.

See the [Homepage Jellyfin widget documentation](https://gethomepage.dev/widgets/services/jellyfin/).

## Radarr and Sonarr Widgets

The media cards use the built-in Radarr and Sonarr widgets at
`http://radarr:7878` and `http://sonarr:8989` over the shared Docker `proxy`
network. Each shows its library size, wanted items, and download queue count.
Detailed queue listings remain disabled.

Use the existing application API keys from **Settings > General > Security**
in each application. Store them as `RADARR_API_KEY` and `SONARR_API_KEY` in the
Ubuntu server's local `.env`. Compose passes them to Homepage as
`HOMEPAGE_VAR_RADARR_API_KEY` and `HOMEPAGE_VAR_SONARR_API_KEY`. Keep the keys
out of Git and `services.yaml`; Homepage does not mount application state.

After updating `.env` and pulling the configuration, run from the repository
root on the Ubuntu server:

```bash
docker compose config --quiet
docker compose up -d --no-deps homepage
```

Open `https://homepage.home.arpa` and confirm both cards show counts without
API errors. Download clients are not required to display library counts.

See the [Radarr](https://gethomepage.dev/widgets/services/radarr/) and
[Sonarr](https://gethomepage.dev/widgets/services/sonarr/) widget documentation.

## Prowlarr Widget

The Prowlarr card uses the built-in widget at `http://prowlarr:9696` over the
shared Docker `proxy` network. It shows indexer queries, grabs, failed queries,
and failed grabs.

Use the existing API key from **Settings > General > Security** in Prowlarr.
Store it as `PROWLARR_API_KEY` in the Ubuntu server's local `.env`; Compose
passes it to Homepage as `HOMEPAGE_VAR_PROWLARR_API_KEY`. Keep the key out of
Git and `services.yaml`. Homepage does not mount Prowlarr runtime state.

After updating `.env` and pulling the configuration, validate and recreate
Homepage from the repository root on the Ubuntu server:

```bash
docker compose config --quiet
docker compose up -d --no-deps homepage
```

Open `https://homepage.home.arpa`, sign in, and confirm the Prowlarr card shows
counts without API errors. With no configured indexers or activity, zero counts
are expected; adding indexers is not required for this widget.

See the [Prowlarr widget documentation](https://gethomepage.dev/widgets/services/prowlarr/).
