#!/usr/bin/env bash
set -euo pipefail
umask 077

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=common.sh
source "${SCRIPT_DIR}/common.sh"

BACKUP_GPG_FILE=""
PASSPHRASE_FILE="${BACKUP_PASSPHRASE_FILE:-/etc/metricasg/backup.passphrase}"
RTO_TARGET_SECONDS="${RTO_TARGET_SECONDS:-7200}"
REQUIRE_QUIESCED=true

usage() {
  cat <<'EOF'
Usage: restore.sh --file <backup.tar.gz.gpg> [--passphrase-file <path>] [--allow-non-quiesced]
Restores ONLY into an isolated per-execution Compose project (metricasg-gater07-restore-<run_id>)
and disposable DB metricasg_restore_db.
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --file) BACKUP_GPG_FILE="${2:?Missing backup file}"; shift 2 ;;
    --passphrase-file) PASSPHRASE_FILE="${2:?Missing passphrase file}"; shift 2 ;;
    --allow-non-quiesced) REQUIRE_QUIESCED=false; shift ;;
    -h|--help) usage; exit 0 ;;
    *) log_error "Unknown argument: $1"; usage; exit 1 ;;
  esac
done

if [[ -z "$BACKUP_GPG_FILE" || ! -f "$BACKUP_GPG_FILE" ]]; then
  log_error "Encrypted backup file not found: ${BACKUP_GPG_FILE}"
  exit 1
fi

if [[ ! -f "$PASSPHRASE_FILE" ]]; then
  log_error "Passphrase file not found: $PASSPHRASE_FILE"
  exit 1
fi

require_commands docker gpg tar sha256sum python openssl

RUN_ID="$(date -u +%Y%m%dt%H%M%S)_$$"
export RESTORE_PROJECT="metricasg-gater07-restore-${RUN_ID}"
export RESTORE_DB_PASSWORD="${RESTORE_DB_PASSWORD:-$(openssl rand -hex 24)}"
export RESTORE_VERIFY_JWT_SECRET="${RESTORE_VERIFY_JWT_SECRET:-$(openssl rand -hex 32)}"

# Guard: verify target volumes do not already exist (never overwrite existing data)
for vol in "${RESTORE_PROJECT}_restore_postgres_data" "${RESTORE_PROJECT}_restore_evidence_data"; do
  if docker volume inspect "$vol" >/dev/null 2>&1; then
    log_error "SAFETY GUARD: Volume already exists: $vol"
    exit 1
  fi
done

START_EPOCH="$(date -u +%s)"
WORK_DIR="$(mktemp -d)"
chmod 700 "$WORK_DIR"
cleanup() {
  local rc=$?
  rm -rf "$WORK_DIR"
  if compose_restore ps -q 2>/dev/null | grep -q .; then
    compose_restore stop || log_warn "Failed to stop restore containers cleanly"
  fi
  exit "$rc"
}
trap cleanup EXIT

log_info "Decrypting and authenticating GPG backup bundle..."
gpg --batch --yes --pinentry-mode loopback \
  --passphrase-file "$PASSPHRASE_FILE" \
  --decrypt -o "${WORK_DIR}/bundle.tar.gz" "$BACKUP_GPG_FILE"

log_info "Validating bundle archive entries against path traversal and unexpected files..."
python - "$(to_host_path "${WORK_DIR}/bundle.tar.gz")" "$(to_host_path "${WORK_DIR}")" <<'PY'
import pathlib, sys, tarfile

archive_path = pathlib.Path(sys.argv[1])
dest_dir = pathlib.Path(sys.argv[2]).resolve()
allowed_names = {"manifest.json", "postgres.dump", "evidences.tar.gz"}

with tarfile.open(archive_path, "r:gz") as tf:
    members = tf.getmembers()
    seen = set()
    for m in members:
        if m.issym() or m.islnk() or m.isdev() or m.isfifo() or not m.isreg():
            raise SystemExit(f"Unsafe tar member type: {m.name}")
        p = pathlib.PurePosixPath(m.name)
        if p.is_absolute() or ".." in p.parts or len(p.parts) != 1 or p.name not in allowed_names:
            raise SystemExit(f"Unexpected or unsafe tar path: {m.name}")
        seen.add(p.name)
    if seen != allowed_names:
        raise SystemExit(f"Archive missing expected members: {allowed_names - seen}")
    tf.extractall(dest_dir, members=members, filter="data")
PY

log_info "Validating manifest schema, allowed tables, quiescence, and SHA-256 hashes..."
MANIFEST_ALEMBIC="$(python - "$(to_host_path "${WORK_DIR}")" "$REQUIRE_QUIESCED" <<'PY'
import hashlib, json, pathlib, sys

work = pathlib.Path(sys.argv[1])
require_quiesced = sys.argv[2] == "true"
manifest = json.loads((work / "manifest.json").read_text(encoding="utf-8"))

if manifest.get("backup_format_version") != "2.0":
    raise SystemExit(f"Unsupported backup_format_version: {manifest.get('backup_format_version')}")
if require_quiesced and not manifest.get("quiesced", False):
    raise SystemExit("Backup is not quiesced; rejected for acceptance restore")

allowed_tables = {
    "ambits", "indicators", "indicator_answers", "ambit_components",
    "users", "companies", "company_memberships", "company_invitations",
    "evaluations", "evaluation_evidences", "notifications", "email_outbox",
}
entity_counts = manifest.get("entity_counts")
if not isinstance(entity_counts, dict) or set(entity_counts.keys()) != allowed_tables:
    raise SystemExit("Manifest entity_counts keys do not match allowed schema whitelist")

for fname, expected in manifest["files"].items():
    actual = hashlib.sha256((work / fname).read_bytes()).hexdigest()
    if actual != expected:
        raise SystemExit(f"Hash mismatch for {fname}: expected {expected}, got {actual}")
print(manifest["alembic_revision"])
PY
)"

log_info "Validating evidences.tar.gz archive entries..."
python - "$(to_host_path "${WORK_DIR}/evidences.tar.gz")" <<'PY'
import pathlib, sys, tarfile

with tarfile.open(sys.argv[1], "r:gz") as tf:
    for m in tf.getmembers():
        if m.issym() or m.islnk() or m.isdev() or m.isfifo():
            raise SystemExit(f"Unsafe evidence member type: {m.name}")
        p = pathlib.PurePosixPath(m.name)
        if p.is_absolute() or ".." in p.parts:
            raise SystemExit(f"Unsafe evidence path: {m.name}")
PY

log_info "Starting isolated restore database (project=${RESTORE_PROJECT})..."
compose_restore up -d restore_db

if compose_restore port restore_db 5432 >/dev/null 2>&1; then
  log_error "SAFETY GUARD: restore_db must not publish ports to host"
  exit 1
fi

for _ in $(seq 1 30); do
  if compose_restore exec -T restore_db pg_isready -U metricasg_restore -d metricasg_restore_db >/dev/null 2>&1; then
    break
  fi
  sleep 2
done

log_info "Restoring PostgreSQL logical dump into metricasg_restore_db (--exit-on-error)..."
compose_restore exec -T restore_db pg_restore \
  -U metricasg_restore -d metricasg_restore_db --clean --if-exists --no-owner --no-privileges --exit-on-error \
  < "${WORK_DIR}/postgres.dump"

log_info "Restoring evidences into isolated restore_evidence_data..."
compose_restore run --rm --no-deps -T --entrypoint sh restore_verifier \
  -c 'tar -xzf - --no-same-owner --no-same-permissions -C /data/evidences' \
  < "${WORK_DIR}/evidences.tar.gz"

log_info "Comparing restored Alembic revision against manifest (${MANIFEST_ALEMBIC})..."
RESTORED_ALEMBIC="$(compose_restore run --rm --no-deps -T restore_verifier python -m alembic current | awk '{print $1}' | tail -n 1)"
if [[ "$RESTORED_ALEMBIC" != "$MANIFEST_ALEMBIC" ]]; then
  log_error "Alembic revision mismatch: restored=${RESTORED_ALEMBIC} expected=${MANIFEST_ALEMBIC}"
  exit 1
fi

log_info "Running evidence reconciliation (read-only orphan check)..."
compose_restore run --rm --no-deps -T restore_verifier python -m app.commands.reconcile_evidences

log_info "Verifying restored entity counts, catalog invariants, and evidence integrity (missing/extra/orphan)..."
MANIFEST_JSON_STR="$(cat "${WORK_DIR}/manifest.json")"
compose_restore run --rm --no-deps -T -e MANIFEST_JSON="$MANIFEST_JSON_STR" restore_verifier python - <<'PY'
import hashlib, json, os, pathlib
from sqlalchemy import text
from app.core.config import settings
from app.database.database import SessionLocal

ALLOWED_TABLES = {
    "ambits", "indicators", "indicator_answers", "ambit_components",
    "users", "companies", "company_memberships", "company_invitations",
    "evaluations", "evaluation_evidences", "notifications", "email_outbox",
}

manifest = json.loads(os.environ["MANIFEST_JSON"])
expected_counts = manifest["entity_counts"]
expected_evidence = manifest.get("evidence_files", {})

with SessionLocal() as db:
    for table in sorted(ALLOWED_TABLES):
        actual_count = int(db.execute(text(f"SELECT COUNT(*) FROM {table}")).scalar_one())
        if actual_count != expected_counts[table]:
            raise SystemExit(f"Count mismatch on {table}: actual={actual_count}, expected={expected_counts[table]}")

    db_keys = {
        row[0]
        for row in db.execute(text("SELECT storage_key FROM evaluation_evidences WHERE storage_key IS NOT NULL")).fetchall()
    }

evidence_root = pathlib.Path(settings.evidence_storage_path)
actual_evidence = {}
if evidence_root.exists():
    for p in sorted(evidence_root.rglob("*")):
        if p.is_file():
            rel = p.relative_to(evidence_root).as_posix()
            actual_evidence[rel] = hashlib.sha256(p.read_bytes()).hexdigest()

missing_on_disk = sorted(set(expected_evidence.keys()) - set(actual_evidence.keys()))
extra_on_disk = sorted(set(actual_evidence.keys()) - set(expected_evidence.keys()))
orphan_db_refs = sorted(db_keys - set(actual_evidence.keys()))

if missing_on_disk or extra_on_disk or orphan_db_refs:
    raise SystemExit(
        f"Evidence integrity error: missing={missing_on_disk}, extra={extra_on_disk}, orphan_db_refs={orphan_db_refs}"
    )
if actual_evidence != expected_evidence:
    raise SystemExit("Evidence file SHA-256 mismatch against manifest")

print(f"Verified {len(ALLOWED_TABLES)} whitelisted tables, {len(actual_evidence)} evidence files, 0 missing/extra/orphan.")
PY

END_EPOCH="$(date -u +%s)"
RTO_SECONDS=$((END_EPOCH - START_EPOCH))
RTO_MET="true"
if (( RTO_SECONDS > RTO_TARGET_SECONDS )); then
  RTO_MET="false"
fi

log_info "RESTORE_STATUS=PASS | RTO_SECONDS=${RTO_SECONDS} | RTO_TARGET_MET=${RTO_MET} (target<=${RTO_TARGET_SECONDS}s) | PROJECT=${RESTORE_PROJECT}"
