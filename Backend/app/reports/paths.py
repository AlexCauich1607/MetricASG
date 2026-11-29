"""Filesystem locations for corporate report resources."""

from pathlib import Path


REPORTS_ROOT = Path(__file__).resolve().parent

TEMPLATES_DIR = REPORTS_ROOT / "templates"
STYLES_DIR = REPORTS_ROOT / "styles"
ASSETS_DIR = REPORTS_ROOT / "assets"

REPORT_TEMPLATE_NAME = "report.html"
