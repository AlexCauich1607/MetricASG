from html.parser import HTMLParser

import pytest

from jinja2 import (
    Environment,
    FileSystemLoader,
    StrictUndefined,
    select_autoescape,
    meta,
)

from app.reports.paths import (
    TEMPLATES_DIR,
    STYLES_DIR,
)

from app.reports.resources import LOGO_URL


HEADER = "components/header.html"
FOOTER = "components/footer.html"


@pytest.fixture
def environment():
    return Environment(
        loader=FileSystemLoader(str(TEMPLATES_DIR)),
        autoescape=select_autoescape(
            enabled_extensions=("html", "xml"),
            default=True,
            default_for_string=True,
        ),
        undefined=StrictUndefined,
    )


class ElementParser(HTMLParser):

    def __init__(self):
        super().__init__()
        self.elements = []

    def handle_starttag(self, tag, attrs):
        self.elements.append((tag, dict(attrs)))


@pytest.mark.parametrize(
    "template_name",
    [HEADER, FOOTER],
)
def test_page_component_exists(template_name):
    assert (TEMPLATES_DIR / template_name).is_file()


@pytest.mark.parametrize(
    "template_name",
    [HEADER, FOOTER],
)
def test_page_component_requires_no_dynamic_context(
    environment,
    template_name,
):
    source = (
        TEMPLATES_DIR / template_name
    ).read_text(encoding="utf-8")

    parsed = environment.parse(source)

    assert meta.find_undeclared_variables(parsed) == set()

    assert environment.get_template(
        template_name
    ).render().strip()


def test_header_preserves_corporate_structure(
    environment,
):
    html = environment.get_template(
        HEADER
    ).render()

    assert 'class="report-header"' in html
    assert 'class="header-brand"' in html
    assert 'class="header-label"' in html

    assert "Metric<b>ASG</b>" in html
    assert "Reporte corporativo ASG" in html


def test_header_uses_only_authorized_logo(
    environment,
):
    html = environment.get_template(
        HEADER
    ).render()

    parser = ElementParser()
    parser.feed(html)

    images = [
        attrs
        for tag, attrs in parser.elements
        if tag == "img"
    ]

    assert len(images) == 1
    assert images[0]["src"] == LOGO_URL
    assert "data:image/png;base64," not in html


def test_header_ignores_untrusted_logo_context(
    environment,
):
    template = environment.get_template(
        HEADER
    )

    baseline = template.render()

    manipulated = template.render(
        logo_url="file:///private.png",
        logo_data="untrusted",
        LOGO_URL="https://example.invalid/logo.png",
    )

    assert baseline == manipulated


def test_footer_preserves_confidentiality_label(
    environment,
):
    html = environment.get_template(
        FOOTER
    ).render()

    assert 'class="report-footer"' in html
    assert "MetricASG &middot; Documento confidencial" in html


def test_footer_has_no_external_resources(
    environment,
):
    html = environment.get_template(
        FOOTER
    ).render()

    parser = ElementParser()
    parser.feed(html)

    assert parser.elements == [
        ("div", {"class": "report-footer"})
    ]


@pytest.mark.parametrize(
    "rule",
    [
        "position: running(report-header);",
        "position: running(report-footer);",
        "content: element(report-header);",
        "content: element(report-footer);",
        "margin: 23mm 18mm 22mm;",
        "width: 174mm;",
        "counter(page, decimal-leading-zero)",
        "counter(pages, decimal-leading-zero)",
    ],
)
def test_corporate_css_preserves_page_rules(rule):
    css = (
        STYLES_DIR / "corporate.css"
    ).read_text(encoding="utf-8")

    assert rule in css


def test_cover_page_excludes_interior_components():
    css = (
        STYLES_DIR / "corporate.css"
    ).read_text(encoding="utf-8")

    start = css.index("@page cover")
    end = css.index(".cover {", start)

    cover_rules = css[start:end]

    assert "margin: 0;" in cover_rules
    assert "@top-center" in cover_rules
    assert "@bottom-left" in cover_rules
    assert "@bottom-right" in cover_rules
    assert cover_rules.count("content: none;") == 3


def test_cover_keeps_independent_page_type():
    css = (
        STYLES_DIR / "corporate.css"
    ).read_text(encoding="utf-8")

    assert "page: cover;" in css
    assert "break-after: page;" in css
