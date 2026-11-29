from pathlib import Path

import pytest
from jinja2 import (
    Environment,
    FileSystemLoader,
    StrictUndefined,
    UndefinedError,
    select_autoescape,
)

from app.reports.paths import (
    ASSETS_DIR,
    REPORTS_ROOT,
    REPORT_TEMPLATE_NAME,
    STYLES_DIR,
    TEMPLATES_DIR,
)


@pytest.fixture
def template_environment():
    return Environment(
        loader=FileSystemLoader(str(TEMPLATES_DIR)),
        autoescape=select_autoescape(
            enabled_extensions=("html", "xml"),
            default_for_string=True,
            default=True,
        ),
        undefined=StrictUndefined,
    )


def test_reports_root_is_absolute():
    assert REPORTS_ROOT.is_absolute()
    assert REPORTS_ROOT.is_dir()
    assert REPORTS_ROOT.name == "reports"


def test_reports_package_exists():
    assert (REPORTS_ROOT / "__init__.py").is_file()


def test_templates_directory_exists():
    assert TEMPLATES_DIR.is_dir()
    assert TEMPLATES_DIR.parent == REPORTS_ROOT


def test_resource_paths_are_inside_reports_package():
    assert STYLES_DIR == REPORTS_ROOT / "styles"
    assert ASSETS_DIR == REPORTS_ROOT / "assets"

    assert STYLES_DIR.is_absolute()
    assert ASSETS_DIR.is_absolute()


def test_base_template_exists():
    path = TEMPLATES_DIR / REPORT_TEMPLATE_NAME

    assert path.is_file()
    assert path.read_text(encoding="utf-8")


def test_resource_paths_do_not_depend_on_working_directory(
    monkeypatch,
    tmp_path,
):
    monkeypatch.chdir(tmp_path)

    from app.reports.paths import TEMPLATES_DIR

    assert Path.cwd() == tmp_path
    assert TEMPLATES_DIR.is_absolute()

    assert (
        TEMPLATES_DIR / REPORT_TEMPLATE_NAME
    ).is_file()


def test_base_template_loads(template_environment):
    template = template_environment.get_template(
        REPORT_TEMPLATE_NAME
    )

    assert template.name == REPORT_TEMPLATE_NAME


def test_base_template_renders_title(template_environment):
    template = template_environment.get_template(
        REPORT_TEMPLATE_NAME
    )

    html = template.render(
        title="MetricASG",
    )

    assert "<title>MetricASG</title>" in html
    assert '<html lang="es">' in html
    assert '<meta charset="utf-8">' in html


def test_base_template_preserves_unicode(template_environment):
    template = template_environment.get_template(
        REPORT_TEMPLATE_NAME
    )

    html = template.render(
        title="Evaluaci\u00f3n de gobernanza",
    )

    assert (
        "<title>Evaluaci\u00f3n de gobernanza</title>"
        in html
    )


def test_base_template_escapes_title(template_environment):
    template = template_environment.get_template(
        REPORT_TEMPLATE_NAME
    )

    html = template.render(
        title="<script>alert(1)</script>",
    )

    assert "<script>" not in html

    assert (
        "&lt;script&gt;alert(1)&lt;/script&gt;"
        in html
    )


def test_base_template_rejects_missing_title(
    template_environment,
):
    template = template_environment.get_template(
        REPORT_TEMPLATE_NAME
    )

    with pytest.raises(UndefinedError):
        template.render()


def test_base_template_supports_content_inheritance(
    template_environment,
):
    child = template_environment.from_string(
        '{% extends "report.html" %}'
        '{% block content %}'
        '<main>Corporate report content</main>'
        '{% endblock %}'
    )

    html = child.render(title="MetricASG")

    assert "<title>MetricASG</title>" in html
    assert "<main>Corporate report content</main>" in html


def test_base_template_supports_styles_inheritance(
    template_environment,
):
    child = template_environment.from_string(
        '{% extends "report.html" %}'
        '{% block styles %}'
        '<style>body { color: #334155; }</style>'
        '{% endblock %}'
    )

    html = child.render(title="MetricASG")

    assert (
        "<style>body { color: #334155; }</style>"
        in html
    )


def test_base_template_has_no_external_resources(
    template_environment,
):
    template = template_environment.get_template(
        REPORT_TEMPLATE_NAME
    )

    html = template.render(title="MetricASG")

    assert "https://" not in html
    assert "http://" not in html
    assert "file://" not in html
    assert "<script" not in html.lower()
