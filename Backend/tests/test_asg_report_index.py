"""Tests for the approved corporate report index."""

from dataclasses import FrozenInstanceError
from html.parser import HTMLParser
import re

import pytest

from jinja2 import (
    Environment,
    FileSystemLoader,
    StrictUndefined,
    UndefinedError,
    select_autoescape,
    meta,
)

from app.reports.paths import (
    TEMPLATES_DIR,
    STYLES_DIR,
)

from app.reports.sections import (
    REPORT_SECTIONS,
    ReportSection,
)


INDEX_TEMPLATE = "components/index.html"

EXPECTED_IDS = (
    "executive-summary",
    "asg-performance",
    "historical-analysis",
    "benchmark",
    "findings",
    "improvement-plan",
    "conclusions",
    "methodology",
)

EXPECTED_TITLES = (
    "Resumen ejecutivo",
    "Desempe\u00f1o ASG",
    "Evoluci\u00f3n hist\u00f3rica",
    "Benchmarking empresarial",
    "Hallazgos y recomendaciones",
    "Plan de mejora",
    "Conclusiones",
    "Notas metodol\u00f3gicas",
)

EXPECTED_DESCRIPTIONS = (
    "Visi\u00f3n general y principales resultados",
    "Resultados ambientales, sociales y de gobernanza",
    "Tendencias y comparaciones metodol\u00f3gicas",
    "Posicionamiento frente al grupo de referencia",
    "Observaciones y oportunidades de mejora",
    "Acciones estrat\u00e9gicas y seguimiento",
    "S\u00edntesis del diagn\u00f3stico empresarial",
    "Alcance, criterios y limitaciones",
)


class IndexParser(HTMLParser):

    def __init__(self):
        super().__init__()
        self.elements = []

    def handle_starttag(self, tag, attrs):
        self.elements.append(
            (tag, dict(attrs))
        )


@pytest.fixture
def environment():

    return Environment(
        loader=FileSystemLoader(
            str(TEMPLATES_DIR)
        ),
        autoescape=select_autoescape(
            enabled_extensions=("html", "xml"),
            default=True,
            default_for_string=True,
        ),
        undefined=StrictUndefined,
    )


@pytest.fixture
def template(environment):

    return environment.get_template(
        INDEX_TEMPLATE
    )


@pytest.fixture
def rendered(template):

    return template.render(
        sections=REPORT_SECTIONS,
    )


@pytest.fixture
def elements(rendered):

    parser = IndexParser()
    parser.feed(rendered)

    return parser.elements


def test_index_component_exists():

    assert (
        TEMPLATES_DIR / INDEX_TEMPLATE
    ).is_file()


def test_section_catalogue_is_tuple():

    assert isinstance(
        REPORT_SECTIONS,
        tuple,
    )

    assert len(REPORT_SECTIONS) == 8

    assert all(
        isinstance(section, ReportSection)
        for section in REPORT_SECTIONS
    )


def test_section_catalogue_preserves_original_order():

    assert tuple(
        section.id
        for section in REPORT_SECTIONS
    ) == EXPECTED_IDS


def test_section_ids_are_unique():

    ids = [
        section.id
        for section in REPORT_SECTIONS
    ]

    assert len(ids) == len(set(ids))


@pytest.mark.parametrize(
    "section",
    REPORT_SECTIONS,
    ids=EXPECTED_IDS,
)
def test_section_ids_are_safe_internal_identifiers(
    section,
):

    assert re.fullmatch(
        r"[a-z][a-z0-9-]*",
        section.id,
    )


def test_section_titles_match_approved_catalogue():

    assert tuple(
        section.title
        for section in REPORT_SECTIONS
    ) == EXPECTED_TITLES


def test_section_descriptions_match_approved_catalogue():

    assert tuple(
        section.description
        for section in REPORT_SECTIONS
    ) == EXPECTED_DESCRIPTIONS


def test_section_metadata_is_immutable():

    with pytest.raises(FrozenInstanceError):

        REPORT_SECTIONS[0].id = "changed"


def test_index_requires_only_sections_context(
    environment,
):

    source = (
        TEMPLATES_DIR / INDEX_TEMPLATE
    ).read_text(encoding="utf-8")

    parsed = environment.parse(source)

    assert meta.find_undeclared_variables(
        parsed
    ) == {"sections"}


def test_index_rejects_missing_sections(
    template,
):

    with pytest.raises(UndefinedError):

        template.render()


def test_index_preserves_editorial_structure(
    rendered,
):

    assert (
        '<section class="toc" id="report-index">'
        in rendered
    )

    assert 'class="section-accent"' in rendered
    assert 'class="section-eyebrow"' in rendered
    assert 'class="section-title"' in rendered
    assert 'class="section-description"' in rendered
    assert 'class="toc-list"' in rendered
    assert 'class="toc-note"' in rendered

    assert "\u00cdndice de contenido" in rendered


def test_index_has_eight_internal_links(
    elements,
):

    links = [
        attrs
        for tag, attrs in elements
        if tag == "a"
    ]

    assert len(links) == 8

    assert tuple(
        link["href"]
        for link in links
    ) == tuple(
        f"#{section_id}"
        for section_id in EXPECTED_IDS
    )


def test_index_target_counters_match_links(
    elements,
):

    counters = [
        attrs
        for tag, attrs in elements
        if tag == "span"
        and attrs.get("class") == "toc-page"
    ]

    assert len(counters) == 8

    assert tuple(
        counter["href"]
        for counter in counters
    ) == tuple(
        f"#{section_id}"
        for section_id in EXPECTED_IDS
    )


def test_index_section_numbers_are_consecutive(
    rendered,
):

    numbers = re.findall(
        r'<span class="toc-number">\s*(\d+)\s*</span>',
        rendered,
    )

    assert numbers == [
        f"{number:02d}"
        for number in range(1, 9)
    ]


def test_index_displays_all_titles_and_descriptions(
    rendered,
):

    for section in REPORT_SECTIONS:

        assert section.title in rendered
        assert section.description in rendered


def test_index_escapes_section_text(
    template,
):

    section = ReportSection(
        id="executive-summary",
        title="<script>alert(1)</script>",
        description='<img src="file:///private.png">',
    )

    html = template.render(
        sections=(section,),
    )

    assert "<script>" not in html
    assert "<img " not in html

    assert "&lt;script&gt;" in html
    assert "&lt;img" in html


def test_index_does_not_require_external_resources(
    elements,
):

    assert not any(
        tag in {
            "img",
            "iframe",
            "script",
            "link",
            "object",
        }
        for tag, attrs in elements
    )

    for tag, attrs in elements:

        if "href" in attrs:

            assert attrs["href"].startswith("#")


def test_index_css_uses_dynamic_target_counter():

    css = (
        STYLES_DIR / "corporate.css"
    ).read_text(encoding="utf-8")

    assert re.search(
        r"\.toc-page\[href\]::after\s*\{\s*"
        r"content:\s*target-counter\(\s*"
        r"attr\(href\)\s*,\s*"
        r"page\s*,\s*decimal-leading-zero\s*\)\s*;",
        css,
    )


def test_index_css_preserves_bookmark():

    css = (
        STYLES_DIR / "corporate.css"
    ).read_text(encoding="utf-8")

    assert re.search(
        r"\.toc\s+\.section-title\s*\{\s*"
        r"bookmark-level:\s*1\s*;",
        css,
    )


def test_index_css_preserves_entry_pagination_rules():

    css = (
        STYLES_DIR / "corporate.css"
    ).read_text(encoding="utf-8")

    assert re.search(
        r"\.toc-link\s*\{[^}]*"
        r"break-inside:\s*avoid\s*;",
        css,
    )


def test_index_css_preserves_return_link_style():

    css = (
        STYLES_DIR / "corporate.css"
    ).read_text(encoding="utf-8")

    assert ".back-to-index {" in css

    assert re.search(
        r"\.back-to-index\s*\{[^}]*"
        r"text-decoration:\s*underline\s*;",
        css,
    )
