import hashlib
import json
import os
import pathlib
import subprocess
import sys
import uuid
from datetime import datetime, timezone

EXCLUDED_DIRS = {
    ".git",
    "node_modules",
    "dist",
    ".angular",
    "playwright-report",
    "playwright-report-preprod",
    "test-results",
    "test-results-preprod",
    "__pycache__",
    ".pytest_cache",
    ".venv",
    "venv",
    "build",
    ".dart_tool",
}
INCLUDED_ROOTS = ("Backend", "Frontend", "deploy", "docs", "scripts")
INCLUDED_ROOT_FILES = (".gitignore",)


def is_excluded(rel_parts: tuple[str, ...], name: str) -> bool:
    if any(part in EXCLUDED_DIRS for part in rel_parts):
        return True
    if name == ".env" or name.startswith(".env.") and name != ".env.example" and name != ".env.preprod.example":
        return True
    if name.endswith((".pyc", ".log", ".gpg", ".enc", ".p12", ".jks")):
        return True
    return False


def git_output(repo_root: pathlib.Path, *args: str) -> str:
    return subprocess.check_output(
        ["git", "-C", str(repo_root), *args],
        text=True,
        stderr=subprocess.DEVNULL,
    ).strip()


def build_manifest(
    repo_root: pathlib.Path,
    *,
    execution_id: str | None = None,
    alembic_revision: str = "unknown",
    image_ids: dict[str, str] | None = None,
) -> dict:
    exec_id = execution_id or f"{datetime.now(timezone.utc).strftime('%Y%m%dT%H%M%SZ')}-{uuid.uuid4().hex[:8]}"
    git_head = git_output(repo_root, "rev-parse", "HEAD")
    git_tree = git_output(repo_root, "rev-parse", "HEAD^{tree}")
    status_lines = [
        line for line in git_output(repo_root, "status", "--porcelain").splitlines() if line.strip()
    ]

    files: dict[str, str] = {}
    for root_file in INCLUDED_ROOT_FILES:
        p = repo_root / root_file
        if not p.is_file():
            raise RuntimeError(f"Required root file missing: {root_file}")
        files[root_file] = hashlib.sha256(p.read_bytes()).hexdigest()

    for root_name in INCLUDED_ROOTS:
        root_path = repo_root / root_name
        if not root_path.exists():
            continue
        for p in sorted(root_path.rglob("*")):
            if not p.is_file():
                continue
            rel = p.relative_to(repo_root)
            if is_excluded(rel.parts, p.name):
                continue
            files[rel.as_posix()] = hashlib.sha256(p.read_bytes()).hexdigest()

    canonical_files = json.dumps(files, sort_keys=True, separators=(",", ":")).encode("utf-8")
    manifest_sha256 = hashlib.sha256(canonical_files).hexdigest()

    return {
        "manifest_version": "1.0",
        "execution_id": exec_id,
        "generated_at_utc": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "git_head": git_head,
        "git_tree": git_tree,
        "git_dirty": len(status_lines) > 0,
        "alembic_revision": alembic_revision,
        "image_ids": image_ids or {},
        "source_file_count": len(files),
        "manifest_sha256": manifest_sha256,
        "files": files,
    }


def main() -> None:
    repo_root = pathlib.Path(sys.argv[1]).resolve()
    out_file = pathlib.Path(sys.argv[2]).resolve()
    alembic_rev = sys.argv[3] if len(sys.argv) > 3 else "unknown"
    image_ids = json.loads(sys.argv[4]) if len(sys.argv) > 4 else {}
    manifest = build_manifest(
        repo_root,
        alembic_revision=alembic_rev,
        image_ids=image_ids,
    )
    out_file.parent.mkdir(parents=True, exist_ok=True)
    out_file.write_text(json.dumps(manifest, indent=2, sort_keys=True), encoding="utf-8")
    print(json.dumps({
        "execution_id": manifest["execution_id"],
        "git_dirty": manifest["git_dirty"],
        "source_file_count": manifest["source_file_count"],
        "manifest_sha256": manifest["manifest_sha256"],
    }))


if __name__ == "__main__":
    main()
