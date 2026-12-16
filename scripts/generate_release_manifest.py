#!/usr/bin/env python3
"""Generate a technical release manifest and component SBOM for MetricASG.

Differentiates technical preparation, local build, artifact publication,
and production deployment without ever recording secrets or inventing results.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import re
import subprocess
import sys
import uuid
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

REPO_ROOT = Path(__file__).resolve().parents[1]

LOCK_FILES = (
    "Backend/requirements.in",
    "Backend/requirements.txt",
    "Backend/requirements-test.in",
    "Backend/requirements-test.txt",
    "Backend/apt-packages.lock",
    "Frontend/metric-asg/package.json",
    "Frontend/metric-asg/package-lock.json",
)


def _sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(65536), b""):
            digest.update(chunk)
    return digest.hexdigest()


def _run_cmd(args: list[str], cwd: Path = REPO_ROOT) -> str | None:
    try:
        proc = subprocess.run(
            args,
            cwd=str(cwd),
            capture_output=True,
            text=True,
            check=True,
            timeout=15,
        )
        return proc.stdout.strip()
    except (OSError, subprocess.SubprocessError):
        return None


def _collect_git_metadata() -> dict[str, Any]:
    branch = _run_cmd(["git", "branch", "--show-current"])
    sha = _run_cmd(["git", "rev-parse", "HEAD"])
    tree = _run_cmd(["git", "rev-parse", "HEAD^{tree}"])
    status = _run_cmd(["git", "status", "--porcelain"]) or ""
    is_clean = status == ""
    diff_stat = None
    untracked_files: list[str] = []
    worktree_fp = hashlib.sha256()
    worktree_fp.update((sha or "").encode("utf-8"))
    worktree_fp.update(b"\n")
    worktree_fp.update(status.encode("utf-8"))

    if not is_clean:
        diff_stat = _run_cmd(["git", "diff", "--stat"])
        diff_raw = _run_cmd(["git", "diff"]) or ""
        staged_raw = _run_cmd(["git", "diff", "--cached"]) or ""
        worktree_fp.update(diff_raw.encode("utf-8"))
        worktree_fp.update(staged_raw.encode("utf-8"))

        untracked_out = _run_cmd(["git", "ls-files", "--others", "--exclude-standard"]) or ""
        for rel in sorted(line.strip() for line in untracked_out.splitlines() if line.strip()):
            untracked_files.append(rel)
            p = REPO_ROOT / rel
            if p.is_file():
                worktree_fp.update(rel.encode("utf-8"))
                worktree_fp.update(_sha256_file(p).encode("utf-8"))

    return {
        "branch": branch,
        "head_sha": sha,
        "tree_sha": tree,
        "is_clean": is_clean,
        "diff_stat": diff_stat,
        "untracked_files": untracked_files,
        "working_tree_fingerprint_sha256": worktree_fp.hexdigest(),
    }


def _collect_base_images() -> list[dict[str, str]]:
    images: list[dict[str, str]] = []
    dockerfile = REPO_ROOT / "Backend" / "Dockerfile"
    if dockerfile.exists():
        for line in dockerfile.read_text(encoding="utf-8").splitlines():
            match = re.match(r"^\s*FROM\s+([^\s]+)", line)
            if match:
                ref = match.group(1)
                if "@" in ref or ":" in ref:
                    images.append({"source": "Backend/Dockerfile", "reference": ref})

    compose = REPO_ROOT / "Backend" / "docker-compose.yml"
    if compose.exists():
        for line in compose.read_text(encoding="utf-8").splitlines():
            match = re.match(r"^\s*image:\s*([^\s#]+)", line)
            if match:
                images.append(
                    {"source": "Backend/docker-compose.yml", "reference": match.group(1)}
                )
    return images


def _parse_apt_lock() -> list[dict[str, str]]:
    apt_lock = REPO_ROOT / "Backend" / "apt-packages.lock"
    if not apt_lock.exists():
        return []
    packages: list[dict[str, str]] = []
    for line in apt_lock.read_text(encoding="utf-8").splitlines():
        stripped = line.strip()
        if not stripped or stripped.startswith("#") or "=" not in stripped:
            continue
        name, version = stripped.split("=", 1)
        packages.append({"name": name, "version": version})
    return packages


def _parse_python_lock(rel_path: str) -> list[dict[str, str]]:
    lock_path = REPO_ROOT / rel_path
    if not lock_path.exists():
        return []
    packages: list[dict[str, str]] = []
    for line in lock_path.read_text(encoding="utf-8").splitlines():
        match = re.match(r"^([A-Za-z0-9_.\-]+)==([^\s\\]+)", line.strip())
        if match:
            packages.append({"name": match.group(1), "version": match.group(2)})
    return packages


def _collect_tool_versions() -> dict[str, str | None]:
    return {
        "git": _run_cmd(["git", "--version"]),
        "python": sys.version.split()[0],
        "uv": _run_cmd(["uv", "--version"]),
        "node": _run_cmd(["node", "--version"]),
        "npm": _run_cmd(["npm", "--version"]),
        "docker": _run_cmd(["docker", "--version"]),
    }


def _build_sbom_components() -> dict[str, Any]:
    components: list[dict[str, Any]] = []
    for pkg in _parse_python_lock("Backend/requirements.txt"):
        components.append(
            {
                "type": "library",
                "scope": "required",
                "name": pkg["name"],
                "version": pkg["version"],
                "purl": f"pkg:pypi/{pkg['name']}@{pkg['version']}",
            }
        )
    runtime_names = {re.sub(r"[-_.]+", "-", p["name"]).lower() for p in _parse_python_lock("Backend/requirements.txt")}
    for pkg in _parse_python_lock("Backend/requirements-test.txt"):
        if re.sub(r"[-_.]+", "-", pkg["name"]).lower() not in runtime_names:
            components.append({"type": "library", "scope": "optional", "name": pkg["name"], "version": pkg["version"], "purl": f"pkg:pypi/{pkg['name']}@{pkg['version']}", "properties": [{"name": "metricasg:usage", "value": "test-only"}]})
    for pkg in _parse_apt_lock():
        components.append(
            {
                "type": "operating-system",
                "scope": "required",
                "name": pkg["name"],
                "version": pkg["version"],
                "purl": f"pkg:deb/debian/{pkg['name']}@{pkg['version']}",
            }
        )

    pkg_lock = REPO_ROOT / "Frontend" / "metric-asg" / "package-lock.json"
    if pkg_lock.exists():
        data = json.loads(pkg_lock.read_text(encoding="utf-8"))
        for pkg_path, meta in data.get("packages", {}).items():
            if not pkg_path or not isinstance(meta, dict):
                continue
            name = meta.get("name") or pkg_path.split("node_modules/")[-1]
            version = meta.get("version")
            if not name or not version:
                continue
            scope = "optional" if meta.get("dev") else "required"
            components.append(
                {
                    "type": "library",
                    "scope": scope,
                    "name": name,
                    "version": version,
                    "purl": f"pkg:npm/{name}@{version}",
                }
            )

    font_root = REPO_ROOT / "Frontend/metric-asg/src/assets/fonts"
    fonts = [
        ("Material Icons", "f7bd4f25f3764883717c09a1fd867f560c9a9581", "Apache-2.0", ["material-icons/MaterialIcons-Regular.ttf", "material-icons/material-icons.css", "material-icons/LICENSE.txt"]),
        ("Bootstrap Icons", "1.11.1", "MIT", ["bootstrap-icons/fonts/bootstrap-icons.woff", "bootstrap-icons/fonts/bootstrap-icons.woff2", "bootstrap-icons/bootstrap-icons.min.css", "bootstrap-icons/LICENSE.txt"]),
        ("Roboto", "1c627bfa375fc51cf86fabeca4f6e08a95f0aa5c", "OFL-1.1", ["roboto/Roboto-Variable.ttf", "roboto/roboto.css", "roboto/OFL.txt"]),
        ("Candara Bold", None, None, ["Candara-Bold.ttf"]),
    ]
    for name, version, license_id, files in fonts:
        component = {"type": "library", "name": name, "scope": "required", "properties": []}
        if version:
            component["version"] = version
        if license_id:
            component["licenses"] = [{"license": {"id": license_id}}]
        else:
            component["properties"].append({"name": "metricasg:license-status", "value": "distribution-rights-unverified-production-blocker"})
        for rel in files:
            digest = _sha256_file(font_root / rel)
            component["properties"].append({"name": "metricasg:file-sha256:" + rel, "value": digest})
        components.append(component)
    for i, component in enumerate(components):
        component["bom-ref"] = f"metricasg-component-{i+1}"

    return {
        "bomFormat": "CycloneDX",
        "specVersion": "1.5",
        "serialNumber": f"urn:uuid:{uuid.uuid4()}",
        "version": 1,
        "metadata": {
            "timestamp": datetime.now(timezone.utc).isoformat(),
            "properties": [{"name": "metricasg:inventory-scope", "value": "partial-preparation-not-production-authorized"}],
            "component": {
                "type": "application",
                "name": "MetricASG",
            },
        },
        "components": components,
    }


def generate_manifest(
    *,
    stage: str,
    target_platform: str,
    built_images: list[str],
    artifacts: list[str],
    audit_refs: list[str],
    test_refs: list[str],
) -> dict[str, Any]:
    locks_sha256: dict[str, str | None] = {}
    for rel in LOCK_FILES:
        path = REPO_ROOT / rel
        locks_sha256[rel] = _sha256_file(path) if path.exists() else None

    artifact_hashes: dict[str, str] = {}
    for raw in artifacts:
        p = Path(raw)
        if p.exists() and p.is_file():
            artifact_hashes[str(p)] = _sha256_file(p)

    return {
        "schema_version": "1.0.0",
        "generated_at_utc": datetime.now(timezone.utc).isoformat(),
        "lifecycle_stage": stage,
        "production_authorized": False,
        "git": _collect_git_metadata(),
        "target_platform": target_platform,
        "locks_sha256": locks_sha256,
        "base_images": _collect_base_images(),
        "system_packages": _parse_apt_lock(),
        "tool_versions": _collect_tool_versions(),
        "built_images": built_images,
        "artifact_hashes": artifact_hashes,
        "audit_references": audit_refs,
        "test_evidence_references": test_refs,
        "sbom_scope": {
            "exhaustive": False,
            "production_prerequisites": ["Exhaustive deployed-artifact SBOM", "Candara distribution rights verified", "License notices included in distribution", "Production approval"],
            "included": [
                "Backend/requirements.txt (Python runtime lock)",
                "Backend/requirements-test.txt (additional test-only dependencies)",
                "Local fonts and associated files (Candara distribution rights pending)",
                "Backend/apt-packages.lock (pinned WeasyPrint/PDF APT packages)",
                "Frontend/metric-asg/package-lock.json (npm lock)",
            ],
            "excluded": [
                "Base OS packages in python:3.11-trixie not listed in apt-packages.lock",
                "All unlisted transitive base OS packages and deployed image contents",
                "Flutter workspace dependencies",
            ],
        },
    }


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Generate MetricASG technical release manifest and SBOM."
    )
    parser.add_argument(
        "--stage",
        choices=("preparation", "local-build", "ci-verified"),
        default="preparation",
    )
    parser.add_argument("--platform", default="linux/amd64")
    parser.add_argument("--output", required=True, help="Output path for manifest JSON")
    parser.add_argument("--sbom-output", help="Optional output path for CycloneDX SBOM JSON")
    parser.add_argument("--built-image", action="append", default=[])
    parser.add_argument("--artifact", action="append", default=[])
    parser.add_argument("--audit-ref", action="append", default=[])
    parser.add_argument("--test-ref", action="append", default=[])
    args = parser.parse_args(argv)

    manifest = generate_manifest(
        stage=args.stage,
        target_platform=args.platform,
        built_images=args.built_image,
        artifacts=args.artifact,
        audit_refs=args.audit_ref,
        test_refs=args.test_ref,
    )

    out_path = Path(args.output)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")

    if args.sbom_output:
        sbom = _build_sbom_components()
        sbom_path = Path(args.sbom_output)
        sbom_path.parent.mkdir(parents=True, exist_ok=True)
        sbom_path.write_text(json.dumps(sbom, indent=2) + "\n", encoding="utf-8")

    return 0


if __name__ == "__main__":
    sys.exit(main())
