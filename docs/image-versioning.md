# Image Versioning

This document defines how Docker image tags should be managed in the HomeLab repository.

## Why Explicit Versions Are Preferred

Explicit image tags make deployments reproducible.

When a compose file pins a specific version, the repository describes the exact software that should run. This improves correctness, makes rollbacks easier, and keeps operational changes visible in Git history.

Explicit versions are especially important for infrastructure services such as DNS and reverse proxy components. These services define platform behavior for everything else in the HomeLab and should not change unexpectedly.

## Why `latest` Is Discouraged

The `latest` tag is mutable. The same compose file can deploy different software on different days without any Git change.

That makes troubleshooting harder, weakens rollback confidence, and breaks the repository's role as the source of truth. It also makes upgrades less deliberate because version changes can arrive implicitly during routine pulls or redeploys.

For the HomeLab, `latest` should be treated as an exception that requires a documented reason.

## Policy

- Infrastructure services must use explicit immutable version tags.
- Applications should use explicit version tags whenever practical.
- Avoid `latest` unless there is a documented reason.
- Avoid floating tags such as `2`, `15`, `stable`, or `main` unless there is a documented justification.
- Prefer fully qualified image names where that improves clarity, such as `docker.io/library/caddy` or `ghcr.io/gethomepage/homepage`.

## Recommended Repository Pattern

The repository should keep image versions directly in Git-managed Compose files:

```yaml
image: docker.io/example/service:1.2.3
```

This keeps the intended infrastructure state explicit and avoids version drift caused by runtime overrides.

## Renovate

Renovate runs on a GitHub-hosted runner using our own GitHub App, scoped to this
repository. The workflow supports manual runs and runs every Sunday at 04:23 UTC
(`23 4 * * 0`). Logs use the `info` level.

Authentication uses the repository variable `RENOVATE_APP_CLIENT_ID` and Actions
secret `RENOVATE_APP_PRIVATE_KEY`. The workflow obtains a temporary installation
token and does not connect to the HomeLab server.

The repository configuration checks Compose images, disables automerge, limits
ordinary update PRs to two, and requires Dependency Dashboard approval before
creating major-update PRs. Independent images are updated separately. Immich
server and machine learning updates share a PR to keep their versions aligned.
Registry migrations and publisher build-number resets require manual review.

Renovate creates and maintains the Dependency Dashboard and proposes image
changes through PRs. Review, merge, and deployment remain manual.

## Expected Update Process

```text
Renovate update PR
↓
Review release notes and configuration changes
↓
Validate
↓
Merge
↓
Deploy manually on the server
```

## Practical Rules

- Check upstream release notes before changing an image tag.
- Upgrade one logical service at a time unless multiple upgrades are intentionally grouped.
- Keep version bumps as explicit Git commits.
- If an image must temporarily stay on `latest`, document why in the compose file and revisit it during future audits.
- Prefer replacing an image with a tag like `v2.0.6` over keeping `latest` when the upstream publishes versioned tags.
