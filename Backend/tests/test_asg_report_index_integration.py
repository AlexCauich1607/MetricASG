"""Integration tests for corporate report navigation."""

from collections import Counter
from html.parser import HTMLParser
from io import BytesIO
import re

import pytest

from jinja2 import ChoiceLoader, DictLoader
from pypdf import PdfReader

from app.reports.sections import REPORT_SECTIONS
from app.reports.resources import (
    LOGO_URL,
    RestrictedReportResourceFetcher,
)
from app.services import asg_pdf_service
from app.services.asg_pdf_service import AsgPdfService

from tests.test_asg_report_page_integration import (
    contains_text,
    has_page_number,
)


INDEX_ID = "report-index"

EXPECTED_IDS = tuple(
    section.id
    for section in REPORT_SECTIONS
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


class NavigationParser(HTMLParser):

    def __init__(self):
        super().__init__()
        self.ids = []
        self.hrefs = []
        self.counter_targets = []

    def handle_starttag(self, tag, attrs):

        attrs = dict(attrs)

        if "id" in attrs:
            self.ids.append(attrs["id"])

        if tag == "a" and "href" in attrs:
            self.hrefs.append(attrs["href"])

        if (
            tag == "span"
            and attrs.get("class") == "toc-page"
        ):
            self.counter_targets.append(
                attrs.get("href")
            )


def parse_navigation(html):

    parser = NavigationParser()
    parser.feed(html)
    parser.close()

    return parser


def install_navigation_template(
    service,
    monkeypatch,
    *,
    include_index=True,
    include_interior=True,
    return_links=True,
):

    name = "__test_report_navigation.html"

    source = [
        '{% extends "corporate_report.html" %}',
    ]

    if include_index:

        source.extend([
            "{% block report_index %}",
            '{% include "components/index.html" %}',
            "{% endblock %}",
        ])

    if include_interior:

        source.extend([
            "{% block interior %}",
            "{% for section in sections %}",
            '<section id="{{ section.id }}" ',
            'style="break-before: page">',
            "<h1>{{ section.title }}</h1>",
            "<p>DESTINATION-{{ loop.index }}-END</p>",
        ])

        if return_links:

            source.append(
                '<a class="back-to-index" '
                'href="#report-index">'
                'Volver al indice</a>'
            )

        source.extend([
            "</section>",
            "{% endfor %}",
            "{% endblock %}",
        ])

    loader = ChoiceLoader([
        DictLoader({
            name: "\n".join(source),
        }),
        service._environment.loader,
    ])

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


def render_reader(service, context):

    pdf = service.render_report_pdf(context)

    assert pdf.startswith(b"%PDF-")

    return PdfReader(BytesIO(pdf))


def annotation_destinations(page):

    destinations = []

    for reference in page.get("/Annots") or []:

        annotation = reference.get_object()

        if annotation.get("/Subtype") != "/Link":
            continue

        destination = annotation.get("/Dest")

        if destination is None:

            action = annotation.get("/A")

            if action is not None:

                action = action.get_object()

                assert action.get("/S") == "/GoTo"

                destination = action.get("/D")

        assert destination is not None

        destinations.append(str(destination))

    return destinations


def test_service_uses_canonical_section_catalogue(
    service,
    context,
):

    prepared = service._prepare_report_context(
        context
    )

    assert prepared["sections"] is REPORT_SECTIONS

    assert "sections" not in context


@pytest.mark.parametrize(
    "untrusted_sections",
    [
        None,
        [],
        [{"id": "injected", "title": "Injected"}],
        "arbitrary",
    ],
)
def test_service_overrides_untrusted_section_catalogue(
    service,
    context,
    untrusted_sections,
):

    context["sections"] = untrusted_sections

    prepared = service._prepare_report_context(
        context
    )

    assert prepared["sections"] is REPORT_SECTIONS

    assert context["sections"] is untrusted_sections


def test_default_report_does_not_include_index(
    service,
    context,
):

    html = service.render_report_html(context)

    navigation = parse_navigation(html)

    assert INDEX_ID not in navigation.ids

    assert not navigation.counter_targets


def test_context_cannot_activate_index_block(
    service,
    context,
):

    context["report_index"] = (
        '<section id="injected">Injected</section>'
    )

    context["include_index"] = True

    html = service.render_report_html(context)

    assert 'id="injected"' not in html

    assert INDEX_ID not in parse_navigation(html).ids


def test_index_without_interior_is_not_rendered(
    service,
    context,
    monkeypatch,
):

    install_navigation_template(
        service,
        monkeypatch,
        include_interior=False,
    )

    html = service.render_report_html(context)

    assert INDEX_ID not in parse_navigation(html).ids

    assert 'class="report-header"' not in html

    assert 'class="report-footer"' not in html


def test_interior_without_index_remains_supported(
    service,
    context,
    monkeypatch,
):

    install_navigation_template(
        service,
        monkeypatch,
        include_index=False,
        return_links=False,
    )

    html = service.render_report_html(context)

    navigation = parse_navigation(html)

    assert INDEX_ID not in navigation.ids

    assert all(
        section_id in navigation.ids
        for section_id in EXPECTED_IDS
    )

    assert 'class="report-header"' in html


def test_integrated_index_precedes_report_sections(
    service,
    context,
    monkeypatch,
):

    install_navigation_template(
        service,
        monkeypatch,
    )

    html = service.render_report_html(context)

    assert (
        html.index("</main>")
        < html.index('id="report-index"')
        < html.index('id="executive-summary"')
    )


def test_integrated_index_has_unique_destinations(
    service,
    context,
    monkeypatch,
):

    install_navigation_template(
        service,
        monkeypatch,
    )

    navigation = parse_navigation(
        service.render_report_html(context)
    )

    counts = Counter(navigation.ids)

    assert counts[INDEX_ID] == 1

    assert all(
        counts[section_id] == 1
        for section_id in EXPECTED_IDS
    )


def test_integrated_index_has_no_broken_html_links(
    service,
    context,
    monkeypatch,
):

    install_navigation_template(
        service,
        monkeypatch,
    )

    navigation = parse_navigation(
        service.render_report_html(context)
    )

    expected_links = [
        f"#{section_id}"
        for section_id in EXPECTED_IDS
    ]

    assert navigation.hrefs[:8] == expected_links

    assert navigation.counter_targets == expected_links

    for href in navigation.hrefs:

        assert href.startswith("#")

        assert navigation.ids.count(href[1:]) == 1


def test_manipulated_catalogue_cannot_change_index(
    service,
    context,
    monkeypatch,
):

    install_navigation_template(
        service,
        monkeypatch,
    )

    baseline = service.render_report_html(context)

    context["sections"] = [
        {
            "id": "external",
            "title": "Injected title",
            "description": "Injected description",
        }
    ]

    manipulated = service.render_report_html(context)

    assert baseline == manipulated


def test_index_without_interior_preserves_single_page(
    service,
    context,
    monkeypatch,
):

    install_navigation_template(
        service,
        monkeypatch,
        include_interior=False,
    )

    reader = render_reader(service, context)

    assert len(reader.pages) == 1

    assert not reader.pages[0].get("/Annots")

    assert INDEX_ID not in reader.named_destinations


def test_navigable_pdf_has_ten_pages(
    service,
    context,
    monkeypatch,
):

    install_navigation_template(
        service,
        monkeypatch,
    )

    reader = render_reader(service, context)

    assert len(reader.pages) == 10

    assert not has_page_number(
        reader.pages[0],
        1,
        10,
    )

    assert contains_text(
        reader.pages[1],
        "\u00cdndice de contenido",
    )

    assert has_page_number(
        reader.pages[1],
        2,
        10,
    )

    for number, page in enumerate(
        reader.pages[2:],
        start=3,
    ):

        assert has_page_number(page, number, 10)

        assert contains_text(
            page,
            f"DESTINATION-{number - 2}-END",
        )


def test_pdf_named_destinations_match_physical_pages(
    service,
    context,
    monkeypatch,
):

    install_navigation_template(
        service,
        monkeypatch,
    )

    reader = render_reader(service, context)

    destinations = reader.named_destinations

    assert INDEX_ID in destinations

    assert reader.get_destination_page_number(
        destinations[INDEX_ID]
    ) == 1

    for page_index, section_id in enumerate(
        EXPECTED_IDS,
        start=2,
    ):

        assert section_id in destinations

        assert reader.get_destination_page_number(
            destinations[section_id]
        ) == page_index


def test_pdf_index_links_resolve_to_all_sections(
    service,
    context,
    monkeypatch,
):

    install_navigation_template(
        service,
        monkeypatch,
    )

    reader = render_reader(service, context)

    targets = annotation_destinations(
        reader.pages[1]
    )

    # A link can produce several PDF annotation
    # rectangles. Validate destination coverage.
    assert set(targets) == set(EXPECTED_IDS)

    for target in targets:

        assert target in reader.named_destinations


def test_pdf_section_links_return_to_index(
    service,
    context,
    monkeypatch,
):

    install_navigation_template(
        service,
        monkeypatch,
    )

    reader = render_reader(service, context)

    for page in reader.pages[2:]:

        assert set(
            annotation_destinations(page)
        ) == {INDEX_ID}


def test_pdf_cover_has_no_navigation_annotations(
    service,
    context,
    monkeypatch,
):

    install_navigation_template(
        service,
        monkeypatch,
    )

    reader = render_reader(service, context)

    assert not reader.pages[0].get("/Annots")


def test_navigable_pdf_requests_only_authorized_logo(
    service,
    context,
    monkeypatch,
):

    install_navigation_template(
        service,
        monkeypatch,
    )

    requested = []

    original_fetch = (
        RestrictedReportResourceFetcher.fetch
    )

    def recording_fetch(self, url, headers=None):

        requested.append(url)

        return original_fetch(
            self,
            url,
            headers,
        )

    monkeypatch.setattr(
        RestrictedReportResourceFetcher,
        "fetch",
        recording_fetch,
    )

    reader = render_reader(service, context)

    assert len(reader.pages) == 10

    assert requested

    assert set(requested) == {LOGO_URL}
