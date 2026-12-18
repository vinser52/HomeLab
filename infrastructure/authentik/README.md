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
