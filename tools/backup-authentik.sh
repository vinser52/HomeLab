#!/usr/bin/env bash

set -Eeuo pipefail
umask 077

if [[ $# -gt 1 ]]; then
  echo "Usage: backup-authentik.sh [DESTINATION]" >&2
  exit 2
fi

repository_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
configured_state_dir="${HOMELAB_STATE_DIR:-}"
configured_storage_dir="${HOMELAB_STORAGE_DIR:-}"
configured_db_password="${AUTHENTIK_DB_PASSWORD:-}"
configured_secret_key="${AUTHENTIK_SECRET_KEY:-}"
if [[ -f "${repository_dir}/.env" ]]; then
  set -a
  # shellcheck disable=SC1091
  source "${repository_dir}/.env"
  set +a
fi
export HOMELAB_STATE_DIR="${configured_state_dir:-${HOMELAB_STATE_DIR:-/homelab/state}}"
export HOMELAB_STORAGE_DIR="${configured_storage_dir:-${HOMELAB_STORAGE_DIR:-/homelab/storage}}"
export AUTHENTIK_DB_PASSWORD="${configured_db_password:-${AUTHENTIK_DB_PASSWORD:-}}"
export AUTHENTIK_SECRET_KEY="${configured_secret_key:-${AUTHENTIK_SECRET_KEY:-}}"
: "${AUTHENTIK_DB_PASSWORD:?AUTHENTIK_DB_PASSWORD is missing}"
: "${AUTHENTIK_SECRET_KEY:?AUTHENTIK_SECRET_KEY is missing}"

for required_command in docker tar gzip sha256sum; do
  command -v "${required_command}" >/dev/null
done

compose=(docker compose --project-directory "${repository_dir}")
data_dir="${HOMELAB_STATE_DIR}/authentik/data"
[[ -d "${data_dir}" ]] || { echo "Missing Authentik data directory." >&2; exit 1; }
destination="${1:-${HOMELAB_STORAGE_DIR}/backups/authentik}"
mkdir -p -- "${destination}"
destination="$(cd -- "${destination}" && pwd -P)"
state_dir="$(cd -- "${HOMELAB_STATE_DIR}" && pwd -P)"
case "${destination}/" in
  "${state_dir}/"*|"${repository_dir}/"*)
    echo "Backup destination must be outside service state and the repository." >&2
    exit 1
    ;;
esac

timestamp="$(date -u +%Y%m%dT%H%M%SZ)"
archive_name="authentik-${timestamp}.tar.gz"
archive="${destination}/${archive_name}"
partial="${destination}/.${archive_name}.partial"
if [[ -e "${archive}" || -e "${partial}" || -e "${archive}.sha256" ]]; then
  echo "Backup already exists for this timestamp." >&2
  exit 1
fi

running_services=()
while IFS= read -r service; do
  case "${service}" in
    authentik-server|authentik-worker) running_services+=("${service}") ;;
  esac
done < <("${compose[@]}" ps --status running --services)
work_dir="$(mktemp -d "${destination}/.authentik-backup.XXXXXX")"
cleanup() {
  result=$?
  trap - EXIT
  if [[ ${#running_services[@]} -gt 0 ]]; then
    if ! "${compose[@]}" start "${running_services[@]}"; then
      echo "Could not restart Authentik; start it manually." >&2
      result=1
    fi
  fi
  rm -rf -- "${work_dir}"
  exit "${result}"
}
trap cleanup EXIT

"${compose[@]}" exec -T authentik-db pg_isready -U authentik -d authentik
if [[ ${#running_services[@]} -gt 0 ]]; then
  "${compose[@]}" stop "${running_services[@]}"
fi

"${compose[@]}" exec -T authentik-db pg_dump -U authentik -d authentik --format=custom > "${work_dir}/database.dump"
# Shell-quoted values can be sourced during recovery without exposing secrets.
printf 'AUTHENTIK_DB_PASSWORD=%q\nAUTHENTIK_SECRET_KEY=%q\n' \
  "${AUTHENTIK_DB_PASSWORD}" "${AUTHENTIK_SECRET_KEY}" > "${work_dir}/secrets.env"
tar --create --gzip --numeric-owner --acls --xattrs --file="${partial}" \
  --directory="${work_dir}" database.dump secrets.env \
  --directory="${HOMELAB_STATE_DIR}/authentik" data
gzip --test "${partial}"
checksum="$(sha256sum "${partial}")"
checksum="${checksum%% *}"
printf '%s  %s\n' "${checksum}" "${archive_name}" > "${work_dir}/checksum"
# Hard links publish complete files without overwriting an existing backup.
ln -- "${partial}" "${archive}"
ln -- "${work_dir}/checksum" "${archive}.sha256"
rm -- "${partial}"
(cd -- "${destination}" && sha256sum --check "${archive_name}.sha256")
echo "Backup verified: ${archive}"
