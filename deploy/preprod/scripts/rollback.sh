#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "${SCRIPT_DIR}/common.sh"

TARGET_TAG=""

usage() {
  cat <<'EOF'
Usage: rollback.sh --tag <previous_image_tag>
Reverts api, reminder_scheduler, and caddy to a previously tagged image.
Does NOT execute automatic alembic downgrade.
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --tag) TARGET_TAG="${2:?Missing tag}"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) log_error "Unknown argument: $1"; usage; exit 1 ;;
  esac
done

if [[ -z "$TARGET_TAG" ]]; then
  log_error "--tag is required"
  usage
  exit 1
fi

require_commands docker
load_env_file
validate_preprod_env

export IMAGE_TAG="$TARGET_TAG"

if ! docker image inspect "metricasg-gater07-api:${TARGET_TAG}" >/dev/null 2>&1; then
  log_error "Target API image not found locally: metricasg-gater07-api:${TARGET_TAG}"
  exit 1
fi

log_info "Checking Alembic schema compatibility with target image ${TARGET_TAG}..."
CURRENT_DB_REV="$(compose_preprod run --rm --no-deps api alembic current 2>/dev/null | awk '{print $1}' | tail -n 1 || true)"
TARGET_HEAD_REV="$(compose_preprod run --rm --no-deps api alembic heads 2>/dev/null | awk '{print $1}' | tail -n 1 || true)"

if [[ -z "$CURRENT_DB_REV" || -z "$TARGET_HEAD_REV" || "$CURRENT_DB_REV" != "$TARGET_HEAD_REV" ]]; then
  log_error "Schema incompatibility detected: DB=${CURRENT_DB_REV:-unknown} vs TargetImage=${TARGET_HEAD_REV:-unknown}"
  log_error "Automatic alembic downgrade is prohibited. Restore pre-deploy backup into isolated restore DB and follow safe recovery procedure."
  exit 1
fi

log_info "Schema compatible (${CURRENT_DB_REV}). Rolling back services to tag=${TARGET_TAG}..."
compose_preprod up -d --no-build api reminder_scheduler caddy

log_info "Verifying API readiness..."
compose_preprod exec -T api python -c "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8000/health/ready', timeout=3)"

log_info "Rollback to ${TARGET_TAG} completed."
