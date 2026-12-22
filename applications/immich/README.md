# Immich

[Immich](https://immich.home.arpa) provides a private photo and video library
for each user. Caddy routes HTTPS to `immich-server:2283`. Only the server
joins `proxy`. PostgreSQL, Valkey and the machine learning service communicate
with the server over `immich-backend` without publishing host ports.

Immich manages its own [library on ZFS](../../docs/storage-layout.md#immich-layout).
To import an existing collection, use the Immich CLI with the owner's account.
This creates independent copies without giving the server access to the source
directories. Copying files directly into the managed library bypasses indexing.

## Authentik

Authentik is the only sign-in provider. Immich automatically redirects users
to Authentik and creates their accounts on first sign-in. Local administrator
registration, password login and Immich passkeys are disabled.

In the [Authentik admin UI](https://auth.home.arpa), configure the following
settings before starting Immich.

1. Follow [group setup](../../infrastructure/authentik/README.md#group-setup).
   Give each user a unique email address and membership in `homelab-users`.
   Add administrators to `immich-admins` as well.
2. Under **Customization > Property Mappings**, create an OAuth2/OpenID
   **Scope Mapping** with scope name `immich` and this expression.

   ```python
   return {"immich_role": "admin" if ak_is_group_member(request.user, name="immich-admins") else "user"}
   ```

3. Create the **Immich** application with slug `immich` and a confidential
   OAuth2/OpenID Connect provider. Use Authorization Code, an RS256 signing
   key, the MFA authentication flow and the per-provider issuer
   `https://auth.home.arpa/application/o/immich/`. Match the client ID and
   secret to `IMMICH_OIDC_CLIENT_ID` and `IMMICH_OIDC_CLIENT_SECRET` in the
   server's private `.env`.
4. Select the `openid`, `email`, `profile` and `immich` scope mappings. Include
   claims in the ID token and register these strict redirect URIs.

   - `https://immich.home.arpa/auth/login`
   - `https://immich.home.arpa/user-settings`
   - `app.immich:///oauth-callback`

5. Bind only `homelab-users` to the application. This group controls access.
   The `immich-admins` group determines the role at each OIDC sign-in.

## Server setup

On the Ubuntu host, set `IMMICH_DB_PASSWORD` in the private `.env` to a
separate random value generated with `openssl rand -hex 32`. Export the
[Caddy root certificate](../../docs/tls.md#container-ca-trust) so the server
can verify Authentik's TLS certificate.

- Set `HOMELAB_UID` and `HOMELAB_GID` to the non-root service account's IDs.
  For Intel Quick Sync, match `HOMELAB_VIDEO_GID` and `HOMELAB_RENDER_GID`
  to the groups owning `/dev/dri/card*` and `/dev/dri/renderD*`.
- Mount `tank/immich` at `${HOMELAB_STORAGE_DIR}/immich` and `tank/backups`
  at `${HOMELAB_STORAGE_DIR}/backups`. Verify both sources with `findmnt`
  before creating the [library and dump directories](../../docs/storage-layout.md#immich-layout).
  Compose rejects missing directories but cannot verify the dataset.
- Under `${HOMELAB_STATE_DIR}/immich`, create `postgresql`, `cache` and
  `model-cache`. The PostgreSQL image manages its own directory permissions.
  Give the service account ownership of the library, dump directory and
  both caches with mode `0700`.

Run these commands from the repository root on the Ubuntu host.

```bash
docker compose config --quiet
docker compose up -d --wait immich-db immich-valkey immich-machine-learning immich-server
```

Open [Immich](https://immich.home.arpa) in a browser that trusts Caddy.
On an empty database, sign in first with a member of both groups so the
first account receives `immich_role=admin`. Verify access to **Administration**.

## Backup and recovery

Immich schedules PostgreSQL dumps and manages retention under
**Administration > Settings > Database Dump Settings**. Compose maps
`/data/backups` to `${HOMELAB_STORAGE_DIR}/backups/immich` on `tank/backups`.
Verify a completed `.sql.gz` file there. A dump contains metadata only.
Recovery requires the matching media tree, including hidden marker files.
Keep copies of both outside the pool.

Immich's built-in dumps are the only database backup for this service.
The [HomeLab state archive](../../tools/README.md#state-backup) excludes
the entire `${HOMELAB_STATE_DIR}/immich` directory. Before an upgrade,
verify a recent dump or create one in **Administration > Job Queues >
Create job > Create Database Dump** and wait for it to finish.
Preserve the original [Authentik identities and provider](../../infrastructure/authentik/README.md#access-recovery).

### Restore a database dump

Use the same application and database versions as the backup. If Immich is
running, pause uploads and let pending jobs finish. Stop only the Immich
services from the repository root on the Ubuntu server.

```bash
docker compose stop immich-server immich-machine-learning immich-valkey immich-db
```

Move any existing PostgreSQL directory aside with the database stopped.
Under `${HOMELAB_STATE_DIR}/immich`, prepare `cache` and `model-cache`
with the ownership and permissions in [Server setup](#server-setup).
The restore creates a new `postgresql` directory and stops if one already exists.
Verify both ZFS mounts and restore the matching media. Preserve hidden
`.immich` markers in both mounts. Select a trusted dump and, in Bash from
the repository root on the Ubuntu server, set
`DUMP` to its absolute host path. This adapts the [Immich restore procedure](https://docs.immich.app/administration/backup-and-restore/#restore-via-command-line)
to the shared HomeLab project.

```bash
(
  set -eo pipefail
  . ./.env
  set -u
  sudo gzip -t -- "${DUMP:?Set DUMP to the backup file}"
  sudo mkdir -m 0755 -- "${HOMELAB_STATE_DIR:-/homelab/state}/immich/postgresql"
  docker compose up -d --wait --force-recreate immich-db
  sudo gzip -dc -- "$DUMP" \
    | sed "s/^SELECT pg_catalog\.set_config('search_path', '', false);$/SELECT pg_catalog.set_config('search_path', 'public, pg_catalog', true);/" \
    | docker compose exec -T immich-db psql -X -U immich -d immich \
        --single-transaction --set ON_ERROR_STOP=on
)
```

After a successful restore, recreate the temporary job queue with
`docker compose up -d --force-recreate immich-valkey` to discard stale jobs.
Run the [Immich startup commands](#server-setup). Verify sign-in, albums
and original downloads before resuming uploads.
