"""Integration tests for corporate report pagination."""

from io import BytesIO
import re

import pytest

from pypdf import PdfReader

from tests.test_asg_report_page_integration import (
    install_test_template,
    page_texts,
    contains_text,
    has_page_number,
)

from app.services.asg_pdf_service import AsgPdfService


HEADER_TEXT = "Reporte corporativo ASG"

FOOTER_TEXT = (
    "MetricASG \u00b7 Documento confidencial"
)


@pytest.fixture
def service():
    return AsgPdfService()


@pytest.fixture
def context():
    return {
        "title": "MetricASG - Corporate report",
        "company": "Empresa de demostraci\u00f3n",
        "sector": "Servicios profesionales",
        "size": "Mediana empresa",
        "evaluation_id": "014",
        "evaluation_date": "28 de noviembre de 2026",
        "methodology": "MetricASG \u00b7 V1.0",
        "generated_date": "28 de noviembre de 2026",
        "year": "2026",
    }


def generate_fixed_sections(total_pages):
    """Generate one trusted test section per interior page."""

    sections = []

    for number in range(2, total_pages + 1):

        style = (
            ' style="break-before: page"'
            if number > 2
            else ""
        )

        sections.append(
            f"<section{style}>"
            f"<h1>SECTION-{number:03d}-END</h1>"
            "<p>Corporate pagination validation.</p>"
            "</section>"
        )

    return "".join(sections)


def render_reader(service, context):

    pdf = service.render_report_pdf(context)

    assert isinstance(pdf, bytes)
    assert pdf.startswith(b"%PDF-")

    return PdfReader(BytesIO(pdf))


def assert_a4(page):

    assert float(page.mediabox.width) * 25.4 / 72 == (
        pytest.approx(210, abs=0.1)
    )

    assert float(page.mediabox.height) * 25.4 / 72 == (
        pytest.approx(297, abs=0.1)
    )


def assert_cover(page, total):

    assert_a4(page)

    assert not has_page_number(page, 1, total)

    assert not contains_text(
        page,
        HEADER_TEXT,
    )

    assert not contains_text(
        page,
        FOOTER_TEXT,
    )

    assert contains_text(
        page,
        "Empresa de demostraci\u00f3n",
    )

    assert contains_text(
        page,
        "Documento confidencial",
    )

    images = list(page.images)

    assert len(images) == 1
    assert images[0].image.size == (419, 545)


def assert_interior_page(page, number, total):

    assert_a4(page)

    plain, layout = page_texts(page)

    assert any(
        HEADER_TEXT.casefold() in text.casefold()
        for text in (plain, layout)
    ), f"Header missing on page {number}"

    assert any(
        FOOTER_TEXT.casefold() in text.casefold()
        for text in (plain, layout)
    ), f"Footer missing on page {number}"

    assert has_page_number(
        page,
        number,
        total,
    ), f"Incorrect pagination on page {number}"

    images = list(page.images)

    assert len(images) == 1

    assert images[0].image.size == (419, 545)

    pattern = (
        r"(?<!\d)(\d{2,})\s*/\s*(\d{2,})(?!\d)"
    )

    expected = [(f"{number:02d}", f"{total:02d}")]

    assert (
        re.findall(pattern, plain) == expected
        or re.findall(pattern, layout) == expected
    ), f"Unexpected pagination values on page {number}"


def assert_document(reader):

    total = len(reader.pages)

    assert total >= 1

    assert_cover(reader.pages[0], total)

    for number, page in enumerate(
        reader.pages[1:],
        start=2,
    ):
        assert_interior_page(
            page,
            number,
            total,
        )


def document_text(reader):

    return " ".join(
        page_texts(page)[1]
        for page in reader.pages
    )


@pytest.mark.parametrize(
    "total_pages",
    [2, 4, 10, 21, 46, 101],
)
def test_fixed_page_reports_preserve_all_page_numbers(
    service,
    context,
    monkeypatch,
    total_pages,
):

    install_test_template(
        service,
        monkeypatch,
        generate_fixed_sections(total_pages),
    )

    reader = render_reader(service, context)

    assert len(reader.pages) == total_pages

    assert_document(reader)

    for number in range(2, total_pages + 1):

        marker = f"SECTION-{number:03d}-END"

        page = reader.pages[number - 1]

        assert contains_text(
            page,
            marker,
        ), f"Section misplaced: {marker}"

    text = document_text(reader)

    for number in range(2, total_pages + 1):

        marker = f"SECTION-{number:03d}-END"

        assert text.count(marker) == 1


def test_continuous_content_paginates_naturally(
    service,
    context,
    monkeypatch,
):

    paragraphs = []

    for number in range(1, 121):

        paragraphs.append(
            f"<p>PARA-{number:03d}-END "
            + (
                "Environmental, social and governance "
                "performance assessment. "
            ) * 10
            + "</p>"
        )

    interior = (
        "<section><h1>Continuous content</h1>"
        + "".join(paragraphs)
        + "</section>"
    )

    install_test_template(
        service,
        monkeypatch,
        interior,
    )

    reader = render_reader(service, context)

    assert len(reader.pages) > 3

    assert_document(reader)

    text = document_text(reader)

    for number in range(1, 121):

        marker = f"PARA-{number:03d}-END"

        assert text.count(marker) == 1

    assert contains_text(
        reader.pages[-1],
        "PARA-120-END",
    ) or "PARA-120-END" in text


def test_long_table_repeats_header_and_preserves_rows(
    service,
    context,
    monkeypatch,
):

    rows = []

    for number in range(1, 151):

        rows.append(
            "<tr>"
            f"<td>ROW-{number:03d}-END</td>"
            "<td>Performance assessment</td>"
            "<td>Validated</td>"
            "</tr>"
        )

    interior = (
        '<section>'
        '<h1>Table pagination</h1>'
        '<table style="width:100%;border-collapse:collapse">'
        '<thead style="display:table-header-group">'
        '<tr>'
        '<th>ROW-IDENTIFIER</th>'
        '<th>Description</th>'
        '<th>Status</th>'
        '</tr>'
        '</thead>'
        '<tbody>'
        + "".join(rows)
        + '</tbody>'
        '</table>'
        '</section>'
    )

    install_test_template(
        service,
        monkeypatch,
        interior,
    )

    reader = render_reader(service, context)

    assert len(reader.pages) > 2

    assert_document(reader)

    text = document_text(reader)

    table_pages = 0

    for page in reader.pages[1:]:

        plain, layout = page_texts(page)

        if re.search(
            r"ROW-\d{3}-END",
            plain + " " + layout,
        ):
            table_pages += 1

            assert contains_text(
                page,
                "ROW-IDENTIFIER",
            )

    assert table_pages > 1

    for number in range(1, 151):

        marker = f"ROW-{number:03d}-END"

        assert text.count(marker) == 1, marker


def test_empty_interior_does_not_create_extra_pages(
    service,
    context,
    monkeypatch,
):

    install_test_template(
        service,
        monkeypatch,
        " \n\t\n ",
    )

    reader = render_reader(service, context)

    assert len(reader.pages) == 1

    assert_document(reader)


def test_page_counters_are_independent_between_renders(
    service,
    context,
    monkeypatch,
):

    for total in (10, 2, 4):

        # Restore test-only loader and template constant
        # after each render to prevent cache contamination.
        with monkeypatch.context() as patch:

            service._environment.cache.clear()

            install_test_template(
                service,
                patch,
                generate_fixed_sections(total),
            )

            reader = render_reader(service, context)

            assert len(reader.pages) == total

            assert_document(reader)

        service._environment.cache.clear()

    cover = render_reader(service, context)

    assert len(cover.pages) == 1

    assert_document(cover)
