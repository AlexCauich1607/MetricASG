#!/usr/bin/env bash
set -euo pipefail
umask 077

# Prevent Git Bash on Windows from rewriting container paths like /data/evidences
export MSYS_NO_PATHCONV=1

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PREPROD_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
REPO_ROOT="$(cd "${PREPROD_DIR}/../.." && pwd)"

to_host_path() {
  if command -v cygpath >/dev/null 2>&1; then
    cygpath -m "$1"
  else
    printf '%s' "$1"
  fi
}

HOST_SCRIPT_DIR="$(to_host_path "$SCRIPT_DIR")"
HOST_PREPROD_DIR="$(to_host_path "$PREPROD_DIR")"
HOST_REPO_ROOT="$(to_host_path "$REPO_ROOT")"

COMPOSE_FILE="${HOST_PREPROD_DIR}/docker-compose.preprod.yml"
LOCAL_COMPOSE_FILE="${HOST_PREPROD_DIR}/docker-compose.preprod.local.yml"
RESTORE_COMPOSE_FILE="${HOST_PREPROD_DIR}/docker-compose.restore.yml"

PREPROD_MODE="${PREPROD_MODE:-remote}"
ENV_FILE="$(to_host_path "${ENV_FILE:-${HOST_PREPROD_DIR}/.env.preprod}")"
PREPROD_PROJECT="metricasg-gater07"

log_info() {
  printf '[%s] [INFO] %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$*"
}

log_warn() {
  printf '[%s] [WARN] %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$*" >&2
}

log_error() {
  printf '[%s] [ERROR] %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$*" >&2
}

require_commands() {
  local cmd
  for cmd in "$@"; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
      log_error "Missing required command: $cmd"
      exit 1
    fi
  done
}

load_env_file() {
  if [[ ! -f "$ENV_FILE" ]]; then
    log_error "Environment file not found: $ENV_FILE"
    exit 1
  fi

  if [[ "$(uname -s)" == "Linux" ]]; then
    local perms
    perms="$(stat -c '%a' "$ENV_FILE" 2>/dev/null || echo "")"
    if [[ -n "$perms" && "$perms" != "600" && "$perms" != "400" ]]; then
      log_warn "Insecure permissions ($perms) on $ENV_FILE; recommended chmod 600"
    fi
  fi

  set -a
  # shellcheck disable=SC1090
  source "$ENV_FILE"
  set +a
}

validate_database_url_structure() {
  local url="$1"
  local expected_user="$2"
  local expected_db="$3"

  python - "$url" "$expected_user" "$expected_db" <<'PY'
import sys
from urllib.parse import urlsplit

url, exp_user, exp_db = sys.argv[1], sys.argv[2], sys.argv[3]
parts = urlsplit(url)

if parts.scheme not in {"postgresql", "postgresql+psycopg2"}:
    raise SystemExit(f"Invalid DATABASE_URL scheme: {parts.scheme}")
if parts.hostname != "db":
    raise SystemExit(f"Invalid DATABASE_URL host: {parts.hostname} (expected 'db')")
if parts.port != 5432:
    raise SystemExit(f"Invalid DATABASE_URL port: {parts.port} (expected 5432)")
if parts.username != exp_user:
    raise SystemExit("DATABASE_URL username does not match expected role")
if not parts.password:
    raise SystemExit("DATABASE_URL password must be non-empty")
if parts.path != f"/{exp_db}":
    raise SystemExit(f"Invalid DATABASE_URL database path: {parts.path} (expected /{exp_db})")
if parts.query or parts.fragment:
    raise SystemExit("DATABASE_URL must not contain query parameters or fragments that alter target")
PY
}

validate_preprod_env() {
  local required_vars=(
    APP_ENV
    POSTGRES_USER
    POSTGRES_PASSWORD
    POSTGRES_DB
    APP_DB_USER
    APP_DB_PASSWORD
    DATABASE_URL
    JWT_SECRET_KEY
    CORS_ORIGINS
  )

  if [[ "$PREPROD_MODE" == "remote" ]]; then
    required_vars+=(METRICASG_DOMAIN ACME_EMAIL)
  elif [[ "$PREPROD_MODE" != "local" ]]; then
    log_error "Unsupported PREPROD_MODE='${PREPROD_MODE}'; expected 'remote' or 'local'"
    exit 1
  fi

  local var_name
  for var_name in "${required_vars[@]}"; do
    if [[ -z "${!var_name:-}" ]]; then
      log_error "Required environment variable is empty: $var_name"
      exit 1
    fi
  done

  if [[ "${POSTGRES_DB}" == "metricasg_db" || "${POSTGRES_DB}" == "metricasg_test_db" || "${POSTGRES_DB}" == "metricasg_restore_db" ]]; then
    log_error "Refusing to operate on reserved/habitual database name: ${POSTGRES_DB}"
    exit 1
  fi

  if [[ "${APP_DB_USER}" == "${POSTGRES_USER}" ]]; then
    log_error "APP_DB_USER must be distinct from administrative POSTGRES_USER"
    exit 1
  fi

  validate_database_url_structure "${DATABASE_URL}" "${APP_DB_USER}" "${POSTGRES_DB}"

  if (( ${#JWT_SECRET_KEY} < 32 )); then
    log_error "JWT_SECRET_KEY must be at least 32 characters"
    exit 1
  fi

  if [[ "$PREPROD_MODE" == "remote" ]]; then
    if [[ "${APP_ENV}" != "production" && "${APP_ENV}" != "prod" ]]; then
      log_error "Remote preproduction requires APP_ENV=production (got '${APP_ENV}')"
      exit 1
    fi
    if [[ "${CORS_ORIGINS}" != https://* ]]; then
      log_error "Remote CORS_ORIGINS must use https://"
      exit 1
    fi
    if [[ "${COOKIE_SECURE:-true}" != "true" ]]; then
      log_error "Remote preproduction requires COOKIE_SECURE=true"
      exit 1
    fi
  else
    if [[ "${APP_ENV}" != "staging" && "${APP_ENV}" != "development" ]]; then
      log_error "Local preproduction validation expects APP_ENV=staging (got '${APP_ENV}')"
      exit 1
    fi
    if [[ "${CORS_ORIGINS}" != http://127.0.0.1:* && "${CORS_ORIGINS}" != http://localhost:* ]]; then
      log_error "Local CORS_ORIGINS must be restricted to http://127.0.0.1:* or http://localhost:*"
      exit 1
    fi
  fi

  if [[ "${SMTP_ENABLED:-false}" == "true" ]]; then
    local smtp_vars=(SMTP_HOST SMTP_USERNAME SMTP_PASSWORD SMTP_FROM_EMAIL INVITATION_PUBLIC_BASE_URL OUTBOX_ENCRYPTION_KEY)
    for var_name in "${smtp_vars[@]}"; do
      if [[ -z "${!var_name:-}" ]]; then
        log_error "SMTP_ENABLED=true requires ${var_name}"
        exit 1
      fi
    done
  fi
}

compose_preprod() {
  local files=(-f "$COMPOSE_FILE")
  if [[ "$PREPROD_MODE" == "local" ]]; then
    files+=(-f "$LOCAL_COMPOSE_FILE")
  fi
  ENV_FILE="$ENV_FILE" docker compose --project-name "$PREPROD_PROJECT" --env-file "$ENV_FILE" "${files[@]}" "$@"
}

compose_restore() {
  local project_name="${RESTORE_PROJECT:?RESTORE_PROJECT must be set explicitly}"
  if [[ "$project_name" == "$PREPROD_PROJECT" || "$project_name" != metricasg-gater07-restore-* ]]; then
    log_error "SAFETY GUARD: Invalid RESTORE_PROJECT='${project_name}'"
    exit 1
  fi
  docker compose --project-name "$project_name" -f "$RESTORE_COMPOSE_FILE" "$@"
}
