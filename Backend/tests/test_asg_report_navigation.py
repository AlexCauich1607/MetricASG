"""Navigation validation and dynamic PDF counter tests."""

import re

import pytest

from jinja2 import ChoiceLoader, DictLoader

from app.reports.navigation import (
    ReportNavigationError,
    validate_report_navigation,
)
from app.reports.sections import REPORT_SECTIONS

from app.services import asg_pdf_service
from app.services.asg_pdf_service import (
    AsgPdfService,
    AsgPdfRenderError,
)

from tests.test_asg_report_index_integration import (
    annotation_destinations,
    render_reader,
)

from tests.test_asg_report_page_integration import (
    contains_text,
    has_page_number,
    page_texts,
)


@pytest.fixture
def service():
    return AsgPdfService()


@pytest.fixture
def context():
    return {
        "title": "MetricASG - Reporte corporativo",
        "company": "Empresa de demostraci\u00f3n",
        "sector": "Servicios profesionales",
        "size": "Mediana empresa",
        "evaluation_id": "014",
        "evaluation_date": "28 de noviembre de 2026",
        "methodology": "MetricASG \u00b7 V1.0",
        "generated_date": "28 de noviembre de 2026",
        "year": "2026",
    }


def install_template(service, monkeypatch, source):

    name = "__test_dynamic_navigation.html"

    loader = ChoiceLoader([
        DictLoader({name: source}),
        service._environment.loader,
    ])

    service._environment.cache.clear()

    monkeypatch.setattr(
        service._environment,
        "loader",
        loader,
    )

    monkeypatch.setattr(
        asg_pdf_service,
        "CORPORATE_TEMPLATE_NAME",
        name,
    )


def install_report(
    service,
    monkeypatch,
    lengths,
):

    assert len(lengths) == len(REPORT_SECTIONS)
    assert all(length >= 1 for length in lengths)

    parts = [
        '{% extends "corporate_report.html" %}',
        '{% block report_index %}',
        '{% include "components/index.html" %}',
        '{% endblock %}',
        '{% block interior %}',
    ]

    for ordinal, (section, length) in enumerate(
        zip(REPORT_SECTIONS, lengths),
        start=1,
    ):

        parts.extend([
            f'<section id="{section.id}" '
            'style="break-before: page">',
            f'<h1>{section.title}</h1>',
            f'<p>START-{ordinal:02d}-END</p>',
            '<a class="back-to-index" '
            'href="#report-index">Volver al indice</a>',
            '</section>',
        ])

        for continuation in range(2, length + 1):

            parts.extend([
                '<section style="break-before: page">',
                f'<h2>Continuation {ordinal} '
                f'- {continuation}</h2>',
                '<p>Pagination validation.</p>',
                '</section>',
            ])

    parts.append('{% endblock %}')

    install_template(
        service,
        monkeypatch,
        "\n".join(parts),
    )


def valid_index_html():

    links = []

    for section in REPORT_SECTIONS:

        links.append(
            f'<a href="#{section.id}">'
            f'{section.title}'
            f'<span class="toc-page" '
            f'href="#{section.id}"></span>'
            '</a>'
        )

    destinations = [
        f'<section id="{section.id}">'
        '<p>Content</p></section>'
        for section in REPORT_SECTIONS
    ]

    return (
        '<section class="toc" id="report-index">'
        + "".join(links)
        + "</section>"
        + "".join(destinations)
    )


@pytest.mark.parametrize(
    "html",
    [
        "",
        '<main class="cover">Cover</main>',
        '<section id="content">Content</section>',
        '<a href="#content">Link</a>'
        '<section id="content">Content</section>',
        '<section id="one"><section id="two">'
        '</section></section>',
    ],
)
def test_valid_documents_without_index(html):

    assert validate_report_navigation(html) is None


def test_valid_complete_index():

    assert (
        validate_report_navigation(valid_index_html())
        is None
    )


@pytest.mark.parametrize(
    "html",
    [
        '<div id="duplicate"></div>'
        '<div id="duplicate"></div>',
        '<div id=""></div>',
        '<div id="   "></div>',
        '<a href="#missing">Broken link</a>',
        '<a href="#">Empty target</a>',
        '<span class="toc-page" href="#missing"></span>',
        '<div id="report-index"></div>',
        '<section class="toc" id="report-index"></section>',
        '<section id="unclosed">',
    ],
)
def test_invalid_navigation_is_rejected(html):

    with pytest.raises(ReportNavigationError):

        validate_report_navigation(html)


def test_duplicate_canonical_destination():

    html = (
        valid_index_html()
        + '<section id="executive-summary"></section>'
    )

    with pytest.raises(ReportNavigationError):

        validate_report_navigation(html)


def test_missing_canonical_destination():

    html = valid_index_html().replace(
        'id="methodology"',
        'id="other"',
        1,
    )

    with pytest.raises(ReportNavigationError):

        validate_report_navigation(html)


def test_counter_target_must_match_section():

    html = valid_index_html().replace(
        'class="toc-page" href="#executive-summary"',
        'class="toc-page" href="#asg-performance"',
        1,
    )

    with pytest.raises(ReportNavigationError):

        validate_report_navigation(html)


def test_missing_index_counter():

    html = valid_index_html().replace(
        '<span class="toc-page" '
        'href="#executive-summary"></span>',
        "",
        1,
    )

    with pytest.raises(ReportNavigationError):

        validate_report_navigation(html)


def test_index_rejects_external_destination():

    html = valid_index_html().replace(
        '<a href="#executive-summary">',
        '<a href="https://example.invalid/">',
        1,
    )

    with pytest.raises(ReportNavigationError):

        validate_report_navigation(html)


def test_index_rejects_duplicate_link():

    html = valid_index_html().replace(
        '</section>',
        '<a href="#executive-summary">Again</a>'
        '</section>',
        1,
    )

    with pytest.raises(ReportNavigationError):

        validate_report_navigation(html)


def test_index_rejects_missing_link():

    html = valid_index_html().replace(
        '<a href="#executive-summary">',
        '<a>',
        1,
    )

    with pytest.raises(ReportNavigationError):

        validate_report_navigation(html)


def test_index_rejects_incorrect_link_order():

    html = valid_index_html().replace(
        '<a href="#executive-summary">',
        '<a href="#asg-performance">',
        1,
    )

    html = html.replace(
        '<a href="#asg-performance">',
        '<a href="#executive-summary">',
        2,
    )

    with pytest.raises(ReportNavigationError):

        validate_report_navigation(html)


@pytest.mark.parametrize(
    "interior",
    [
        '<a href="#missing">Invalid</a>',
        '<div id="duplicate"></div>'
        '<div id="duplicate"></div>',
        '<section id="report-index"></section>',
    ],
)
def test_service_rejects_invalid_navigation_before_pdf(
    service,
    context,
    monkeypatch,
    interior,
):

    source = (
        '{% extends "corporate_report.html" %}'
        '{% block interior %}'
        + interior
        + '{% endblock %}'
    )

    install_template(
        service,
        monkeypatch,
        source,
    )

    def unexpected_render(*args, **kwargs):
        pytest.fail("Invalid HTML reached PDF renderer")

    monkeypatch.setattr(
        service,
        "_render_document",
        unexpected_render,
    )

    with pytest.raises(AsgPdfRenderError) as error:

        service.render_report_pdf(context)

    assert isinstance(
        error.value.__cause__,
        ReportNavigationError,
    )


def test_default_cover_remains_supported(
    service,
    context,
):

    reader = render_reader(service, context)

    assert len(reader.pages) == 1


def expected_pages(lengths):

    pages = []
    current = 3

    for length in lengths:

        pages.append(current)
        current += length

    return pages


def assert_printed_index_numbers(page, section_pages):

    texts = [
        re.sub(r"\s+", "", text)
        for text in page_texts(page)
    ]

    for section, number in zip(
        REPORT_SECTIONS,
        section_pages,
        strict=True,
    ):

        title = re.escape(
            re.sub(r"\s+", "", section.title)
        )

        description = re.escape(
            re.sub(r"\s+", "", section.description)
        )

        counter = rf"{number:02d}"

        patterns = (
            title + description + counter,
            title + counter + description,
        )

        assert any(
            re.search(pattern, text)
            for pattern in patterns
            for text in texts
        ), (
            f"Incorrect printed index counter: "
            f"{section.id}; expected {number:02d}"
        )


@pytest.mark.parametrize(
    "lengths",
    [
        (1, 1, 1, 1, 1, 1, 1, 1),
        (1, 8, 2, 1, 2, 3, 1, 1),
        (1, 10, 5, 2, 5, 19, 1, 1),
        (1, 30, 25, 15, 10, 15, 2, 1),
    ],
    ids=[
        "standard",
        "conventional",
        "extended",
        "three-digit",
    ],
)
def test_dynamic_index_matches_physical_destinations(
    service,
    context,
    monkeypatch,
    lengths,
):

    install_report(
        service,
        monkeypatch,
        lengths,
    )

    reader = render_reader(service, context)

    total = 2 + sum(lengths)
    section_pages = expected_pages(lengths)

    assert len(reader.pages) == total

    index_page = reader.pages[1]

    assert has_page_number(index_page, 2, total)

    assert_printed_index_numbers(
        index_page,
        section_pages,
    )

    assert set(
        annotation_destinations(index_page)
    ) == {
        section.id
        for section in REPORT_SECTIONS
    }

    assert reader.get_destination_page_number(
        reader.named_destinations["report-index"]
    ) == 1

    for ordinal, (section, number) in enumerate(
        zip(REPORT_SECTIONS, section_pages),
        start=1,
    ):

        destination = (
            reader.named_destinations[section.id]
        )

        assert reader.get_destination_page_number(
            destination
        ) == number - 1

        page = reader.pages[number - 1]

        assert contains_text(
            page,
            f"START-{ordinal:02d}-END",
        )

        assert has_page_number(
            page,
            number,
            total,
        )

        assert set(
            annotation_destinations(page)
        ) == {"report-index"}

    assert not reader.pages[0].get("/Annots")


def test_pdf_outline_contains_index_and_sections(
    service,
    context,
    monkeypatch,
):

    install_report(
        service,
        monkeypatch,
        (1,) * 8,
    )

    reader = render_reader(service, context)

    def flatten(items):

        for item in items:

            if isinstance(item, list):
                yield from flatten(item)

            else:
                yield item

    bookmarks = list(flatten(reader.outline))

    expected = {
        "\u00cdndice de contenido": 1,
        **{
            section.title: index
            for index, section in enumerate(
                REPORT_SECTIONS,
                start=2,
            )
        },
    }

    for title, page_index in expected.items():

        matching = [
            bookmark
            for bookmark in bookmarks
            if getattr(bookmark, "title", None) == title
        ]

        assert len(matching) == 1, title

        assert reader.get_destination_page_number(
            matching[0]
        ) == page_index


def test_navigation_failure_does_not_contaminate_service(
    service,
    context,
    monkeypatch,
):

    with monkeypatch.context() as patch:

        install_template(
            service,
            patch,
            '{% extends "corporate_report.html" %}'
            '{% block interior %}'
            '<a href="#missing">Broken</a>'
            '{% endblock %}',
        )

        with pytest.raises(AsgPdfRenderError):

            service.render_report_html(context)

    service._environment.cache.clear()

    reader = render_reader(service, context)

    assert len(reader.pages) == 1
