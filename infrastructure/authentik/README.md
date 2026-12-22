# Authentik

Authentik provides local identity and authentication at `https://auth.home.arpa`.

## Deployment

The stack contains `authentik-server`, `authentik-worker`, and `authentik-db`.
Server and worker use the same pinned authentik image. PostgreSQL is reachable
only on the internal `authentik-backend` network. Server and worker also join
`proxy`; only the server has a Caddy route, to port `9000`. No new host ports,
Docker socket, or separate proxy outpost are required. The embedded outpost
handles proxy authentication without a separate outpost container.

Server and worker run as `${HOMELAB_UID}:${HOMELAB_GID}`. Prepare their shared
`${HOMELAB_STATE_DIR}/authentik/data` directory with that ownership. PostgreSQL's
official entrypoint prepares its own `${HOMELAB_STATE_DIR}/authentik/postgresql`
directory and drops privileges to its database user.

Both secrets are required in the server's local `.env`:

- `AUTHENTIK_DB_PASSWORD` authenticates the server and worker to PostgreSQL.
- `AUTHENTIK_SECRET_KEY` signs session cookies and is shared by server and worker.
  Changing it invalidates active sessions.

Generate independent values, for example with `openssl rand -hex 32` and
`openssl rand -hex 64`, respectively. Keep them across container replacements.
The administrator's login password is separate and is set through the web UI.
The public base URL is explicitly configured as `https://auth.home.arpa`.

Run from the repository root:

```bash
docker compose config --quiet
docker compose up -d authentik-db authentik-server authentik-worker
docker compose ps authentik-db authentik-server authentik-worker
```

Caddy must load the route from the current `Caddyfile`. Its admin API is disabled,
so apply route changes by recreating only Caddy after validating its configuration.

## Administrator And MFA

Open `https://auth.home.arpa/if/flow/initial-setup/` using a browser that trusts
the Caddy root CA. Create the initial `akadmin` password interactively.
In **System > Settings**, verify Base URL is `https://auth.home.arpa`.

Enroll a TOTP authenticator in the user's authenticator settings and create
recovery codes. Keep the codes somewhere accessible without authentik. Test a
fresh login in a private browser window to confirm the authentication flow
actually requests the second factor. Do not remove the working session until
the new login succeeds.

## Application Access

The invitation flow assigns `homelab-users` for
[Homepage](../../applications/homepage/README.md#authentication) and
[Immich](../../applications/immich/README.md#authentik). Immich administrators
also need `immich-admins`. Access to
[Grafana](../../applications/monitoring/README.md#authentication) and the
[Technitium console](../../docs/dns.md#web-ui-authentication) requires
separate group memberships. Keep `akadmin` and service accounts outside these
groups. An application without access bindings allows all users.

### Group Setup

1. In **Directory > Groups > Create**, create `homelab-users`, `immich-admins`, `grafana-users`,
   `grafana-admins` and `technitium-admins` as independent groups. Leave superuser status off,
   with no parent groups or Authentik roles.
2. For manual enrollment, use **Directory > Users > New User > Internal User**.
   Enter the username, name and email, then set a password using **Reset password**.
   Add the user to `homelab-users` manually for Homepage and Immich access.
3. To assign a group, open the account under **Directory > Users** and select
   **Groups > Add to existing group**. For Grafana, assign `grafana-users`
   for viewing or `grafana-admins` for server administration. Assign
   `technitium-admins` only to full Technitium administrators. These groups
   grant no administrative privileges in Authentik.

### Invitation Setup

1. Open **Directory > Invitations > New Invitation**. Under **Flow**, select
   **Create a new enrollment flow with invitation stage**.
2. Set **Flow Name** to `HomeLab Enrollment`, **Flow Slug** to
   `homelab-enrollment`, **Invitation Stage Name** to `homelab-invitation`,
   and **User type** to **Internal**. Disable **Continue flow without invitation**
   to require a valid invitation. Click **Create Enrollment Flow**.
3. Before sharing any links, open **Flows and Stages > Stages**. Edit the
   generated User Write stage `invitation-enrollment-user-write-homelab-enrollment`.
   Set **Group** to `homelab-users` and save. This applies only to enrollment
   through this flow. Leave the default authentication flow unchanged.
4. Verify that opening `https://auth.home.arpa/if/flow/homelab-enrollment/`
   in a signed-out browser without an invitation cannot create an account.

### Invite a User

1. Under **Directory > Invitations > New Invitation**, select the existing
   **HomeLab Enrollment** flow. Give the invitation a unique name, enable
   **Single use** and set a short expiration (for example, 48 hours).
2. Click **Create Invitation > Copy Link**. Share the link privately with the
   intended recipient. Anyone with the link and network access can redeem it.
   Copying the link requires no SMTP configuration.
3. The recipient opens the link while signed out, chooses a username and
   password, and supplies a name and email. Verify membership under
   **Directory > Users > [username] > Groups**.

See [Invitations](https://docs.goauthentik.io/users-sources/user/invitations/)
and [User Write](https://docs.goauthentik.io/add-secure-apps/flows-stages/stages/user_write/).

## Health

The three containers have Docker health checks. `ak healthcheck` checks the
server or worker; PostgreSQL uses `pg_isready`.

`https://auth.home.arpa/-/health/ready/` checks the server and database through
Caddy. A Uptime Kuma HTTP monitor can use that URL. Readiness alone does not
verify an interactive login or MFA.

## Backup And Restore

On the Ubuntu server, run:

```bash
./tools/backup-authentik.sh
```

The default destination is `${HOMELAB_STORAGE_DIR}/backups/authentik`.
Run with access to Docker, the local `.env`, and the authentik data directory.
The script briefly stops the running authentik server and worker, keeps
PostgreSQL running for `pg_dump`, and restarts the same services even if the
backup fails. Each verified archive contains:

- `database.dump`: PostgreSQL custom-format dump.
- `data/`: uploaded files and generated application files.
- `secrets.env`: shell-quoted authentik database password and secret key.

Archives and checksums are private files. A `.partial` archive is incomplete.

For recovery, first verify the archive with `sha256sum --check`, then extract it
into a private temporary directory. Stop server and worker. Restore the two
authentik variables from `secrets.env` into the deployment environment without
overwriting unrelated `.env` entries. Restore `data/` with the configured
ownership. Start PostgreSQL, recreate an empty `authentik` database owned by
`authentik`, and restore `database.dump` with `pg_restore -U authentik -d authentik`.
Only recreate or replace the database when performing an intentional restore.
Recreate server and worker so they load the restored environment, then check
readiness, administrator login, and MFA.

## Access Recovery

With SSH access and a healthy database, a short-lived recovery link can be
generated for the administrator:

```bash
docker compose exec authentik-server ak create_recovery_key 10 akadmin
```

The link grants administrator access and expires after ten minutes. Generate it
only when needed and do not save it in logs or Git. It cannot repair an unavailable
database; use the backup for data recovery.

References: [installation](https://docs.goauthentik.io/install-config/install/docker-compose/),
[backup and restore](https://docs.goauthentik.io/sys-mgmt/ops/backup-restore/),
[login recovery](https://docs.goauthentik.io/troubleshooting/login/).
