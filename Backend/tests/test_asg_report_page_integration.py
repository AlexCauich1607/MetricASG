from io import BytesIO
import re

import pytest

from jinja2 import ChoiceLoader, DictLoader
from pypdf import PdfReader

from app.reports.resources import (
    LOGO_URL,
    RestrictedReportResourceFetcher,
)
from app.services import asg_pdf_service
from app.services.asg_pdf_service import AsgPdfService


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


def install_test_template(
    service,
    monkeypatch,
    interior,
):
    """Install trusted test-only template inheritance."""

    name = "__test_corporate_interior.html"

    source = (
        '{% extends "corporate_report.html" %}'
        '{% block interior %}'
        + interior
        + '{% endblock %}'
    )

    loader = ChoiceLoader(
        [
            DictLoader({name: source}),
            service._environment.loader,
        ]
    )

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


def page_texts(page):
    return (
        " ".join(
            (page.extract_text() or "").split()
        ),
        " ".join(
            (
                page.extract_text(
                    extraction_mode="layout"
                ) or ""
            ).split()
        ),
    )


def contains_text(page, expected):
    return any(
        expected.casefold() in text.casefold()
        for text in page_texts(page)
    )


def has_page_number(page, number, total):
    pattern = (
        rf"(?<!\d){number:02d}\s*/\s*"
        rf"{total:02d}(?!\d)"
    )

    return any(
        re.search(pattern, text)
        for text in page_texts(page)
    )


def test_cover_only_omits_running_components(
    service,
    context,
):
    html = service.render_report_html(context)

    assert '<main class="cover">' in html
    assert 'class="report-header"' not in html
    assert 'class="report-footer"' not in html
    assert html.count("<img ") == 1


def test_whitespace_only_interior_omits_components(
    service,
    context,
    monkeypatch,
):
    install_test_template(
        service,
        monkeypatch,
        " \n\t ",
    )

    html = service.render_report_html(context)

    assert 'class="report-header"' not in html
    assert 'class="report-footer"' not in html


def test_interior_includes_running_components(
    service,
    context,
    monkeypatch,
):
    install_test_template(
        service,
        monkeypatch,
        '<section><h1>Interior content</h1></section>',
    )

    html = service.render_report_html(context)

    assert html.count('class="report-header"') == 1
    assert html.count('class="report-footer"') == 1
    assert html.count(f'src="{LOGO_URL}"') == 2

    assert "<h1>Interior content</h1>" in html
    assert "&lt;h1&gt;" not in html


def test_interior_components_follow_cover(
    service,
    context,
    monkeypatch,
):
    install_test_template(
        service,
        monkeypatch,
        '<section id="interior-probe">Interior</section>',
    )

    html = service.render_report_html(context)

    assert (
        html.index("</main>")
        < html.index('class="report-header"')
        < html.index('class="report-footer"')
        < html.index('id="interior-probe"')
    )


def test_interior_preserves_dynamic_text_escaping(
    service,
    context,
    monkeypatch,
):
    install_test_template(
        service,
        monkeypatch,
        '<section><p>{{ interior_text }}</p></section>',
    )

    context["interior_text"] = (
        '<img src="file:///private.png">'
    )

    html = service.render_report_html(context)

    assert html.count("<img ") == 2
    assert "&lt;img" in html

    assert context["interior_text"] not in html


def test_context_cannot_supply_arbitrary_interior_html(
    service,
    context,
):
    context["interior_content"] = (
        '<section id="injected">Injected</section>'
    )

    context["interior"] = (
        '<img src="file:///private.png">'
    )

    html = service.render_report_html(context)

    assert 'id="injected"' not in html
    assert "file:///private.png" not in html
    assert 'class="report-header"' not in html


def test_cover_only_remains_single_page(
    service,
    context,
):
    reader = PdfReader(
        BytesIO(service.render_report_pdf(context))
    )

    assert len(reader.pages) == 1

    page = reader.pages[0]

    assert not has_page_number(page, 1, 1)
    assert not contains_text(
        page,
        "Reporte corporativo ASG",
    )

    assert len(list(page.images)) == 1


def test_single_interior_page_has_header_footer_and_number(
    service,
    context,
    monkeypatch,
):
    install_test_template(
        service,
        monkeypatch,
        '<section><h1>Interior page one</h1></section>',
    )

    reader = PdfReader(
        BytesIO(service.render_report_pdf(context))
    )

    assert len(reader.pages) == 2

    cover, interior = reader.pages

    assert not has_page_number(cover, 1, 2)

    assert not contains_text(
        cover,
        "Reporte corporativo ASG",
    )

    assert contains_text(
        interior,
        "Interior page one",
    )

    assert contains_text(
        interior,
        "Reporte corporativo ASG",
    )

    assert contains_text(
        interior,
        "MetricASG \u00b7 Documento confidencial",
    )

    assert has_page_number(interior, 2, 2)


def test_multiple_interior_pages_repeat_components(
    service,
    context,
    monkeypatch,
):
    interior = (
        '<section><h1>Interior alpha</h1></section>'
        '<section style="break-before: page">'
        '<h1>Interior beta</h1></section>'
        '<section style="break-before: page">'
        '<h1>Interior gamma</h1></section>'
    )

    install_test_template(
        service,
        monkeypatch,
        interior,
    )

    reader = PdfReader(
        BytesIO(service.render_report_pdf(context))
    )

    assert len(reader.pages) == 4

    assert not has_page_number(reader.pages[0], 1, 4)

    for number, marker in enumerate(
        ["Interior alpha", "Interior beta", "Interior gamma"],
        start=2,
    ):
        page = reader.pages[number - 1]

        assert contains_text(page, marker)

        assert contains_text(
            page,
            "Reporte corporativo ASG",
        )

        assert contains_text(
            page,
            "MetricASG \u00b7 Documento confidencial",
        )

        assert has_page_number(page, number, 4)

        assert float(page.mediabox.width) * 25.4 / 72 == (
            pytest.approx(210, abs=0.1)
        )

        assert float(page.mediabox.height) * 25.4 / 72 == (
            pytest.approx(297, abs=0.1)
        )


def test_multipage_report_requests_only_authorized_logo(
    service,
    context,
    monkeypatch,
):
    install_test_template(
        service,
        monkeypatch,
        '<section><h1>Interior content</h1></section>',
    )

    requested = []

    original_fetch = (
        RestrictedReportResourceFetcher.fetch
    )

    def recording_fetch(self, url, headers=None):
        requested.append(url)

        return original_fetch(self, url, headers)

    monkeypatch.setattr(
        RestrictedReportResourceFetcher,
        "fetch",
        recording_fetch,
    )

    reader = PdfReader(
        BytesIO(service.render_report_pdf(context))
    )

    assert len(reader.pages) == 2

    assert requested
    assert set(requested) == {LOGO_URL}

    for page in reader.pages:
        images = list(page.images)

        assert images
        assert all(
            image.image.size == (419, 545)
            for image in images
        )
