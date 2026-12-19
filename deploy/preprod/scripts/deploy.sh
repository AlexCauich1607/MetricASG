#!/usr/bin/env bash
set -euo pipefail
umask 077

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "${SCRIPT_DIR}/common.sh"

WITH_BACKUP=true
SKIP_BUILD=false
ALLOW_DIRTY=false
IMAGE_TAG="${IMAGE_TAG:-preprod}"
DEPLOY_LOG_FILE="${DEPLOY_LOG_FILE:-/var/log/metricasg-gater07/deploys.log}"
CANDIDATE_MANIFEST_FILE="${CANDIDATE_MANIFEST_FILE:-${PREPROD_DIR}/candidate_manifest.json}"

usage() {
  cat <<'EOF'
Usage: deploy.sh [--local] [--no-backup] [--skip-build] [--allow-dirty] [--tag <tag>]
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --local) PREPROD_MODE="local"; shift ;;
    --no-backup) WITH_BACKUP=false; shift ;;
    --skip-build) SKIP_BUILD=true; shift ;;
    --allow-dirty) ALLOW_DIRTY=true; shift ;;
    --tag) IMAGE_TAG="${2:?Missing tag value}"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) log_error "Unknown argument: $1"; usage; exit 1 ;;
  esac
done

export IMAGE_TAG

require_commands docker git df awk python
load_env_file
validate_preprod_env

if ! docker compose version >/dev/null 2>&1; then
  log_error "Docker Compose v2 plugin is required"
  exit 1
fi

if [[ "$PREPROD_MODE" == "remote" && "$ALLOW_DIRTY" == "false" ]]; then
  if [[ -n "$(git -C "${HOST_REPO_ROOT}" status --porcelain)" ]]; then
    log_error "Remote deployment requires a clean Git working tree (or explicit --allow-dirty override)"
    exit 1
  fi
fi

GIT_COMMIT="$(git -C "${HOST_REPO_ROOT}" rev-parse HEAD)"
GIT_TREE="$(git -C "${HOST_REPO_ROOT}" rev-parse 'HEAD^{tree}')"
log_info "Preflight OK | mode=${PREPROD_MODE} commit=${GIT_COMMIT} tree=${GIT_TREE} tag=${IMAGE_TAG}"

if [[ "$WITH_BACKUP" == "true" ]]; then
  if compose_preprod ps -q db 2>/dev/null | grep -q .; then
    log_info "Running pre-deploy backup before upgrade..."
    "${SCRIPT_DIR}/backup.sh" --label "pre-deploy-${IMAGE_TAG}"
  else
    log_info "No running db container found; skipping pre-deploy backup."
  fi
fi

if [[ "$SKIP_BUILD" == "false" ]]; then
  log_info "Building preproduction images (tag=${IMAGE_TAG})..."
  compose_preprod build
fi

log_info "Stopping api and reminder_scheduler before migrations to prevent concurrent writes..."
if compose_preprod ps -q api reminder_scheduler 2>/dev/null | grep -q .; then
  compose_preprod stop api reminder_scheduler
fi

log_info "Starting PostgreSQL service..."
compose_preprod up -d db

log_info "Waiting for PostgreSQL healthcheck..."
db_ready=false
for _ in $(seq 1 30); do
  if compose_preprod exec -T db pg_isready -U "${POSTGRES_USER}" -d "${POSTGRES_DB}" >/dev/null 2>&1; then
    db_ready=true
    break
  fi
  sleep 2
done
if [[ "$db_ready" != "true" ]]; then
  log_error "PostgreSQL failed to become ready within timeout"
  exit 1
fi

log_info "Applying Alembic migrations from single controlled runner (admin role)..."
ADMIN_DSN="postgresql://${POSTGRES_USER}:${POSTGRES_PASSWORD}@db:5432/${POSTGRES_DB}"
compose_preprod run --rm --no-deps -T -e DATABASE_URL="$ADMIN_DSN" api python -m alembic upgrade head
ALEMBIC_REV="$(compose_preprod run --rm --no-deps -T -e DATABASE_URL="$ADMIN_DSN" api python -m alembic current | awk '{print $1}' | tail -n 1)"
ALEMBIC_HEAD="$(compose_preprod run --rm --no-deps -T -e DATABASE_URL="$ADMIN_DSN" api python -m alembic heads | awk '{print $1}' | tail -n 1)"
if [[ -z "$ALEMBIC_REV" || "$ALEMBIC_REV" != "$ALEMBIC_HEAD" ]]; then
  log_error "Alembic migration verification failed: current=${ALEMBIC_REV:-empty} head=${ALEMBIC_HEAD:-empty}"
  exit 1
fi

log_info "Ensuring least-privilege application database role (${APP_DB_USER})..."
compose_preprod run --rm --no-deps -T \
  -e ADMIN_DATABASE_URL="$ADMIN_DSN" \
  -e APP_DB_USER="$APP_DB_USER" \
  -e APP_DB_PASSWORD="$APP_DB_PASSWORD" \
  -e POSTGRES_DB="$POSTGRES_DB" \
  api python - < "${SCRIPT_DIR}/ensure_db_roles.py"

log_info "Starting api, reminder_scheduler, and caddy..."
compose_preprod up -d api reminder_scheduler caddy

log_info "Verifying API readiness..."
api_ready=false
for _ in $(seq 1 24); do
  if compose_preprod exec -T api python -c "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8000/health/ready', timeout=3)" >/dev/null 2>&1; then
    api_ready=true
    break
  fi
  sleep 5
done
if [[ "$api_ready" != "true" ]]; then
  log_error "status=FAILED | API /health/ready did not pass within 120s"
  exit 1
fi

log_info "Verifying scheduler healthcheck..."
sched_ready=false
for _ in $(seq 1 12); do
  if compose_preprod exec -T reminder_scheduler python -m app.commands.run_reminder_scheduler --healthcheck >/dev/null 2>&1; then
    sched_ready=true
    break
  fi
  sleep 5
done
if [[ "$sched_ready" != "true" ]]; then
  log_error "status=DEGRADED | Scheduler healthcheck failed after 60s"
  exit 1
fi

log_info "Verifying Caddy edge and Web/API routing..."
if [[ "$PREPROD_MODE" == "local" ]]; then
  EDGE_URL="http://127.0.0.1:${LOCAL_HTTP_PORT:-8080}"
else
  EDGE_URL="https://${METRICASG_DOMAIN}"
fi
python - "$EDGE_URL" <<'PY'
import json, sys, time, urllib.error, urllib.request

base = sys.argv[1].rstrip("/")
for attempt in range(1, 6):
    try:
        with urllib.request.urlopen(f"{base}/", timeout=10) as r:
            html = r.read().decode("utf-8", errors="replace")
            if r.status != 200 or "<app-root>" not in html:
                raise SystemExit(f"Frontend check failed: status={r.status}")

        with urllib.request.urlopen(f"{base}/health/ready", timeout=10) as r:
            body = json.loads(r.read().decode("utf-8"))
            if r.status != 200 or body.get("status") != "ready":
                raise SystemExit(f"API edge check failed: status={r.status}, body={body}")
        print("Edge Web/API routing verified:", base)
        break
    except (urllib.error.URLError, urllib.error.HTTPError) as exc:
        if attempt == 5:
            raise
        time.sleep(2)
PY

API_IMG_ID="$(docker image inspect -f '{{.Id}}' "metricasg-gater07-api:${IMAGE_TAG}")"
CADDY_IMG_ID="$(docker image inspect -f '{{.Id}}' "metricasg-gater07-caddy:${IMAGE_TAG}")"
python "${HOST_SCRIPT_DIR}/generate_candidate_manifest.py" "$HOST_REPO_ROOT" "$(to_host_path "$CANDIDATE_MANIFEST_FILE")" "$ALEMBIC_REV" \
  "{\"api\":\"${API_IMG_ID}\",\"caddy\":\"${CADDY_IMG_ID}\"}"

mkdir -p "$(dirname "$DEPLOY_LOG_FILE")" 2>/dev/null || DEPLOY_LOG_FILE="${PREPROD_DIR}/deploys.log"
printf '%s | status=OK | mode=%s | commit=%s | tree=%s | tag=%s | alembic=%s\n' \
  "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$PREPROD_MODE" "$GIT_COMMIT" "$GIT_TREE" "$IMAGE_TAG" "$ALEMBIC_REV" \
  >> "$DEPLOY_LOG_FILE"

log_info "status=OK | Deployment verified (alembic=${ALEMBIC_REV})."
