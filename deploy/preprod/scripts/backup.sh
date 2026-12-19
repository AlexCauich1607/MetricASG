#!/usr/bin/env bash
set -euo pipefail
umask 077

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "${SCRIPT_DIR}/common.sh"

LABEL="daily"
SKIP_S3=false
OFFSITE_EXPORT_DIR=""
QUIESCE=true

usage() {
  cat <<'EOF'
Usage: backup.sh [--local] [--label <name>] [--skip-s3] [--offsite-export <dir>] [--no-quiesce]
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --local) PREPROD_MODE="local"; shift ;;
    --label) LABEL="${2:?Missing label}"; shift 2 ;;
    --skip-s3) SKIP_S3=true; shift ;;
    --offsite-export) OFFSITE_EXPORT_DIR="${2:?Missing offsite dir}"; shift 2 ;;
    --no-quiesce) QUIESCE=false; shift ;;
    -h|--help) usage; exit 0 ;;
    *) log_error "Unknown argument: $1"; usage; exit 1 ;;
  esac
done

require_commands docker git sha256sum gpg tar python
load_env_file
validate_preprod_env

BACKUP_ROOT="${BACKUP_DIR:-/var/backups/metricasg-gater07}"
PASSPHRASE_FILE="${BACKUP_PASSPHRASE_FILE:-/etc/metricasg/backup.passphrase}"

if [[ ! -f "$PASSPHRASE_FILE" ]]; then
  log_error "Backup passphrase file missing: $PASSPHRASE_FILE"
  exit 1
fi

mkdir -p "$BACKUP_ROOT"
chmod 700 "$BACKUP_ROOT"

STAMP="$(date -u +%Y%m%dT%H%M%SZ)"
WORK_DIR="$(mktemp -d "${BACKUP_ROOT}/work_${STAMP}_${LABEL}.XXXXXX")"
chmod 700 "$WORK_DIR"

SERVICES_TO_RESUME=()
QUIESCENCE_VERIFIED=false

check_service_health() {
  local svc="$1"
  local attempt
  for attempt in $(seq 1 12); do
    case "$svc" in
      api)
        if compose_preprod exec -T api python -c "import urllib.request; urllib.request.urlopen('http://127.0.0.1:8000/health/ready', timeout=3)" >/dev/null 2>&1; then
          return 0
        fi
        ;;
      reminder_scheduler)
        if compose_preprod exec -T reminder_scheduler python -m app.commands.run_reminder_scheduler --healthcheck >/dev/null 2>&1; then
          return 0
        fi
        ;;
      *)
        return 0
        ;;
    esac
    sleep 5
  done
  return 1
}

recover_services() {
  local backup_rc=$?
  local recovery_rc=0
  if (( ${#SERVICES_TO_RESUME[@]} > 0 )); then
    log_info "Restoring previously running services: ${SERVICES_TO_RESUME[*]}..."
    compose_preprod up -d "${SERVICES_TO_RESUME[@]}" || recovery_rc=$?
    if (( recovery_rc == 0 )); then
      local svc
      for svc in "${SERVICES_TO_RESUME[@]}"; do
        if ! check_service_health "$svc"; then
          recovery_rc=1
          log_error "RECOVERY_HEALTH_FAILURE: Service '${svc}' failed post-recovery healthcheck"
        fi
      done
    else
      log_error "RECOVERY_FAILURE: Failed to restart services (${SERVICES_TO_RESUME[*]}), recovery_rc=${recovery_rc}"
    fi
  fi
  rm -rf "$WORK_DIR"
  if (( backup_rc != 0 )); then
    if (( recovery_rc != 0 )); then
      log_error "BOTH_BACKUP_AND_RECOVERY_FAILED: backup_rc=${backup_rc}, recovery_rc=${recovery_rc}"
    fi
    exit "$backup_rc"
  fi
  exit "$recovery_rc"
}
trap recover_services EXIT

if [[ "$QUIESCE" == "true" ]]; then
  if compose_preprod ps --status running -q api 2>/dev/null | grep -q .; then
    SERVICES_TO_RESUME+=("api")
  fi
  if compose_preprod ps --status running -q reminder_scheduler 2>/dev/null | grep -q .; then
    SERVICES_TO_RESUME+=("reminder_scheduler")
  fi
  if (( ${#SERVICES_TO_RESUME[@]} > 0 )); then
    log_info "Quiescing running services (${SERVICES_TO_RESUME[*]}) for DB/evidence consistency..."
    compose_preprod stop "${SERVICES_TO_RESUME[@]}"
  fi
  # Verify neither api nor reminder_scheduler is running during snapshot
  if compose_preprod ps --status running -q api reminder_scheduler 2>/dev/null | grep -q .; then
    log_error "Quiescence verification failed: api or reminder_scheduler is still running"
    exit 1
  fi
  QUIESCENCE_VERIFIED=true
fi

log_info "Creating logical PostgreSQL dump (custom format)..."
compose_preprod exec -T db pg_dump -U "${POSTGRES_USER}" -d "${POSTGRES_DB}" -Fc --no-owner --no-privileges \
  > "${WORK_DIR}/postgres.dump"

log_info "Archiving evidence storage volume..."
compose_preprod run --rm --no-deps -T --entrypoint sh api -c 'tar -czf - -C /data/evidences .' \
  > "${WORK_DIR}/evidences.tar.gz"

log_info "Collecting Alembic revision, entity counts, catalog invariants, and evidence hashes..."
ALEMBIC_REV="$(compose_preprod run --rm --no-deps -T -e DATABASE_URL="postgresql://${POSTGRES_USER}:${POSTGRES_PASSWORD}@db:5432/${POSTGRES_DB}" api python -m alembic current | awk '{print $1}' | tail -n 1)"
if [[ -z "$ALEMBIC_REV" ]]; then
  log_error "Failed to determine Alembic revision"
  exit 1
fi

DB_METADATA_JSON="$(compose_preprod run --rm --no-deps -T api python - <<'PY'
import hashlib, json, pathlib
from sqlalchemy import text
from app.core.config import settings
from app.database.database import SessionLocal

TABLES = (
    "ambits",
    "indicators",
    "indicator_answers",
    "ambit_components",
    "users",
    "companies",
    "company_memberships",
    "company_invitations",
    "evaluations",
    "evaluation_evidences",
    "notifications",
    "email_outbox",
)

with SessionLocal() as db:
    counts = {t: int(db.execute(text(f"SELECT COUNT(*) FROM {t}")).scalar_one()) for t in TABLES}

evidence_root = pathlib.Path(settings.evidence_storage_path)
evidence_files = {}
if evidence_root.exists():
    for p in sorted(evidence_root.rglob("*")):
        if p.is_file():
            rel = p.relative_to(evidence_root).as_posix()
            evidence_files[rel] = hashlib.sha256(p.read_bytes()).hexdigest()

print(json.dumps({"entity_counts": counts, "evidence_files": evidence_files}))
PY
)"

GIT_COMMIT="$(git -C "${HOST_REPO_ROOT}" rev-parse HEAD)"
GIT_TREE="$(git -C "${HOST_REPO_ROOT}" rev-parse 'HEAD^{tree}')"
PG_SHA="$(sha256sum "${WORK_DIR}/postgres.dump" | awk '{print $1}')"
EV_SHA="$(sha256sum "${WORK_DIR}/evidences.tar.gz" | awk '{print $1}')"

python - "$(to_host_path "${WORK_DIR}/manifest.json")" "$STAMP" "$LABEL" "$GIT_COMMIT" "$GIT_TREE" "$ALEMBIC_REV" "$QUIESCENCE_VERIFIED" "$PG_SHA" "$EV_SHA" "$DB_METADATA_JSON" <<'PY'
import json, pathlib, sys

out_path = pathlib.Path(sys.argv[1])
meta = json.loads(sys.argv[10])
counts = meta["entity_counts"]
quiesced = sys.argv[7] == "true"
manifest = {
    "backup_format_version": "2.0",
    "encryption": "gpg-symmetric-aes256-mdc",
    "timestamp_utc": sys.argv[2],
    "label": sys.argv[3],
    "git_commit": sys.argv[4],
    "git_tree": sys.argv[5],
    "alembic_revision": sys.argv[6],
    "quiesced": quiesced,
    "acceptance_eligible": quiesced,
    "files": {
        "postgres.dump": sys.argv[8],
        "evidences.tar.gz": sys.argv[9],
    },
    "entity_counts": counts,
    "catalog_invariants": {
        "ambits": counts.get("ambits", 0),
        "indicators": counts.get("indicators", 0),
        "indicator_answers": counts.get("indicator_answers", 0),
        "ambit_components": counts.get("ambit_components", 0),
    },
    "evidence_files": meta["evidence_files"],
}
out_path.write_text(json.dumps(manifest, indent=2, sort_keys=True), encoding="utf-8")
PY

BUNDLE_NAME="metricasg_gater07_${STAMP}_${LABEL}.tar.gz"
GPG_NAME="${BUNDLE_NAME}.gpg"
STAGED_GPG="${WORK_DIR}/${GPG_NAME}"
OUT_LOCAL="${BACKUP_ROOT}/${GPG_NAME}"

tar -czf "${WORK_DIR}/${BUNDLE_NAME}" -C "${WORK_DIR}" postgres.dump evidences.tar.gz manifest.json
gpg --batch --yes --pinentry-mode loopback \
  --passphrase-file "$PASSPHRASE_FILE" \
  --symmetric --cipher-algo AES256 --s2k-digest-algo SHA512 --s2k-mode 3 --s2k-count 65011712 \
  -o "${STAGED_GPG}" "${WORK_DIR}/${BUNDLE_NAME}"

# Validate GPG packet before publishing atomically
gpg --batch --pinentry-mode loopback --passphrase-file "$PASSPHRASE_FILE" --list-packets "${STAGED_GPG}" >/dev/null
sha256sum "${STAGED_GPG}" > "${WORK_DIR}/${GPG_NAME}.sha256"

# Atomic publish only after full validation
mv "${STAGED_GPG}" "${OUT_LOCAL}"
sed "s|${WORK_DIR}/||g" "${WORK_DIR}/${GPG_NAME}.sha256" > "${OUT_LOCAL}.sha256"
chmod 600 "${OUT_LOCAL}" "${OUT_LOCAL}.sha256"

if [[ -n "$OFFSITE_EXPORT_DIR" ]]; then
  mkdir -p "$OFFSITE_EXPORT_DIR"
  chmod 700 "$OFFSITE_EXPORT_DIR"
  cp -p "${OUT_LOCAL}" "${OUT_LOCAL}.sha256" "${OFFSITE_EXPORT_DIR}/"
  log_info "Offsite encrypted backup exported (without decryption key) to ${OFFSITE_EXPORT_DIR}"
fi

if [[ "$SKIP_S3" == "false" ]]; then
  if [[ -z "${BACKUP_S3_BUCKET:-}" ]]; then
    log_error "BACKUP_S3_BUCKET is not configured (use --skip-s3 for local-only test)"
    exit 1
  fi
  require_commands aws
  DAY_OF_WEEK="$(date -u +%u)"
  S3_TIER="daily"
  if [[ "$DAY_OF_WEEK" == "7" ]]; then
    S3_TIER="weekly"
  fi
  aws s3 cp "${OUT_LOCAL}" "s3://${BACKUP_S3_BUCKET}/preprod/${S3_TIER}/${GPG_NAME}" --sse AES256 --only-show-errors
  aws s3 cp "${OUT_LOCAL}.sha256" "s3://${BACKUP_S3_BUCKET}/preprod/${S3_TIER}/${GPG_NAME}.sha256" --sse AES256 --only-show-errors
  log_info "Encrypted backup uploaded to s3://${BACKUP_S3_BUCKET}/preprod/${S3_TIER}/${GPG_NAME}"
fi

log_info "Backup completed: ${OUT_LOCAL} (quiesced=${QUIESCENCE_VERIFIED})"
