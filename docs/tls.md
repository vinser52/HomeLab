# TLS

The HomeLab uses Caddy's internal CA for local HTTPS.

This is LAN-only TLS:

- No public CA is used.
- Let's Encrypt is not used.
- No ports are opened to the Internet.
- DNS names stay under `home.arpa`.

Caddy issues certificates for HomeLab service names such as `homepage.home.arpa`, `dns.home.arpa`, `speedtest.home.arpa`, `glances.home.arpa`, and `status.home.arpa`.

Browsers and operating systems will warn until Caddy's root CA is trusted on each client device. After the root CA is trusted once, certificates issued by this Caddy instance are trusted automatically.

Do not commit Caddy certificates, private keys, or CA material to Git. Caddy stores this runtime material under:

```text
${HOMELAB_STATE_DIR}/caddy/data
```

The expected root certificate path is:

```text
${HOMELAB_STATE_DIR}/caddy/data/caddy/pki/authorities/local/root.crt
```

To locate the certificate, run this Bash block from the repository root
on the Ubuntu server.

```bash
(
  set -e
  . ./.env
  find "${HOMELAB_STATE_DIR:-/homelab/state}/caddy/data" -name root.crt
)
```

## Container CA Trust

Containers that make HTTPS requests to HomeLab services need to trust the Caddy
root CA independently of the host or browser. A single shared public certificate
is exported to:

```text
${HOMELAB_STATE_DIR}/trust/caddy-root.crt
```

Caddy keeps its original CA material in its own state directory. The shared
`trust` directory contains only public CA certificates, never private keys.
Keep the directory writable only by its administrative owner, with mode `0755`,
and public certificates readable with mode `0644`.

With Caddy running, export the public root certificate from the repository
root on the Ubuntu server. The Bash block loads the server's private `.env`
so the destination matches the Compose bind mount.

```bash
(
  set -eo pipefail
  . ./.env
  trust="${HOMELAB_STATE_DIR:-/homelab/state}/trust"
  root=/data/caddy/pki/authorities/local/root.crt
  install -d -m 0755 "$trust"
  docker compose cp "caddy:$root" "$trust/caddy-root.crt"
  chmod 0644 "$trust/caddy-root.crt"
  docker compose exec -T caddy cat "$root" | sha256sum
  sha256sum "$trust/caddy-root.crt"
)
```

The two SHA256 values must match. Do not mount Caddy's private PKI directory
into application containers.

Grafana mounts the entire shared directory read-only at `/etc/homelab-ca`,
with automatic host-directory creation disabled, and points Generic OAuth's
`tls_client_ca` to `/etc/homelab-ca/caddy-root.crt`. Its `SSL_CERT_DIR` includes
`/etc/ssl/certs:/etc/homelab-ca` so the default Go HTTP client used for JWKS
retrieval trusts the same CA while retaining standard trust locations.
Homepage, Immich Server and Uptime Kuma mount the same directory read-only. Node.js reads
`NODE_EXTRA_CA_CERTS=/etc/homelab-ca/caddy-root.crt` at startup to trust
Authentik and HTTPS monitoring targets alongside the standard certificate authorities.
Technitium mounts the same directory read-only and sets
`SSL_CERT_DIR=/etc/ssl/certs:/etc/homelab-ca` for .NET's OIDC requests.
Create the shared directory before starting Technitium, even on a new host
where Caddy has yet to generate its root. Export the CA before testing SSO.

A directory mount makes replacement files visible without remounting an individual
certificate. Applications may still cache trust and require a restart.

Renewal of service certificates or intermediate certificates under the same root
does not require changing the shared root. If the root CA itself changes, re-export
it once, verify the fingerprint, and restart dependent clients to reload trust.
Update device trust stores as well. Distribution is explicit; Caddy does not
automatically synchronize this shared export. Keep the export outside Git.

## macOS Trust Setup

1. Copy `root.crt` from the HomeLab server to the Mac.
2. Open Keychain Access.
3. Import `root.crt` into the System keychain.
4. Open the imported certificate.
5. Set Trust to Always Trust.
6. Close the certificate window and approve the change.

After trusting the CA, this should work without `-k`:

```bash
curl -I https://homepage.home.arpa
```

## iOS And iPadOS Trust Setup

1. Transfer or open `root.crt` on the device.
2. Install the downloaded configuration profile.
3. Open Settings.
4. Go to General > About > Certificate Trust Settings.
5. Enable full trust for the Caddy root certificate.

After this, Safari and apps that use the system trust store should trust HomeLab HTTPS certificates issued by Caddy.
