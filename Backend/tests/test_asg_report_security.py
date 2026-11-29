from html.parser import HTMLParser
from io import BytesIO

import pytest

from markupsafe import Markup
from PIL import Image
from pypdf import PdfReader

from app.reports import resources
from app.reports.resources import (
    LOGO_URL,
    RestrictedReportResourceFetcher,
)
from app.services import asg_pdf_service
from app.services.asg_pdf_service import (
    AsgPdfRenderError,
    AsgPdfService,
)


REQUIRED_FIELDS = (
    "title",
    "company",
    "evaluation_id",
    "evaluation_date",
    "methodology",
    "generated_date",
    "year",
)


TEXT_FIELDS = REQUIRED_FIELDS + ("sector", "size")


class ReportHTMLParser(HTMLParser):
    """Collect actual HTML elements, not escaped text."""

    def __init__(self):
        super().__init__()
        self.elements = []

    def handle_starttag(self, tag, attrs):
        self.elements.append((tag, tuple(attrs)))

    def handle_startendtag(self, tag, attrs):
        self.handle_starttag(tag, attrs)


def parse_elements(html):
    parser = ReportHTMLParser()
    parser.feed(html)
    parser.close()
    return parser.elements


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


@pytest.mark.parametrize(
    "payload",
    [
        "<script>alert(1)</script>",
        '<img src="https://example.invalid/probe.png">',
        '<img src="file:///private.png">',
        '<iframe src="https://example.invalid/"></iframe>',
        '<style>body { display: none; }</style>',
        '<link rel="stylesheet" href="https://example.invalid/a.css">',
        '"><img src="file:///private.png" onerror="alert(1)">',
        '</title><script>alert(1)</script>',
    ],
)
def test_dynamic_payload_does_not_create_html_elements(
    service,
    context,
    payload,
):
    baseline = parse_elements(
        service.render_report_html(context)
    )

    for field in TEXT_FIELDS:
        context[field] = payload

    # All selected payloads are at most 55 characters
    # except some longer strings. Normalize company
    # class for a structural comparison.
    actual_html = service.render_report_html(context)

    actual = parse_elements(actual_html)

    def normalize(elements):
        result = []

        for tag, attributes in elements:
            normalized = []

            for name, value in attributes:
                if (
                    name == "class"
                    and value
                    and value.startswith("company-name")
                ):
                    value = "company-name"

                normalized.append((name, value))

            result.append((tag, tuple(normalized)))

        return result

    assert normalize(actual) == normalize(baseline)

    assert payload not in actual_html

    images = [
        dict(attrs)
        for tag, attrs in actual
        if tag == "img"
    ]

    assert len(images) == 1
    assert images[0]["src"] == LOGO_URL


@pytest.mark.parametrize(
    "field",
    REQUIRED_FIELDS,
)
@pytest.mark.parametrize(
    "invalid_value",
    [None, "", " \t\n ", 123, True],
)
def test_required_fields_reject_invalid_values(
    service,
    context,
    field,
    invalid_value,
):
    context[field] = invalid_value

    with pytest.raises(AsgPdfRenderError) as captured:
        service.render_report_html(context)

    assert isinstance(
        captured.value.__cause__,
        ValueError,
    )

    assert field in str(captured.value.__cause__)


@pytest.mark.parametrize(
    "field",
    TEXT_FIELDS,
)
def test_report_rejects_pretrusted_markup(
    service,
    context,
    field,
):
    context[field] = Markup(
        '<img src="file:///private.png">'
    )

    with pytest.raises(AsgPdfRenderError) as captured:
        service.render_report_html(context)

    assert isinstance(
        captured.value.__cause__,
        ValueError,
    )


@pytest.mark.parametrize(
    "field",
    ["sector", "size"],
)
@pytest.mark.parametrize(
    "invalid_value",
    [123, True, [], {}],
)
def test_optional_fields_reject_non_string_values(
    service,
    context,
    field,
    invalid_value,
):
    context[field] = invalid_value

    with pytest.raises(AsgPdfRenderError):
        service.render_report_html(context)


@pytest.mark.parametrize(
    "injected_class",
    [
        "long",
        "medium",
        '"><img src="file:///private.png">',
    ],
)
def test_report_overrides_untrusted_company_class(
    service,
    context,
    injected_class,
):
    context["company_class"] = injected_class

    html = service.render_report_html(context)

    assert 'class="company-name "' in html
    assert html.count("<img ") == 1


def test_report_resource_url_cannot_be_overridden(
    service,
    context,
):
    context.update(
        {
            "logo_url": "file:///private.png",
            "logo_data": "untrusted",
            "LOGO_URL": "https://example.invalid/logo.png",
        }
    )

    elements = parse_elements(
        service.render_report_html(context)
    )

    images = [
        dict(attrs)
        for tag, attrs in elements
        if tag == "img"
    ]

    assert len(images) == 1
    assert images[0]["src"] == LOGO_URL


def test_integrated_pdf_only_requests_authorized_logo(
    service,
    context,
    monkeypatch,
    tmp_path,
):
    private_image = tmp_path / "private.png"

    Image.new(
        "RGB",
        (35, 35),
        "red",
    ).save(private_image)

    context["company"] = (
        f'<img src="{private_image.as_uri()}">'
    )

    context["sector"] = (
        '<img src="https://example.invalid/probe.png">'
    )

    context["methodology"] = (
        '<script>alert(1)</script>'
    )

    requested_urls = []

    original_fetch = (
        RestrictedReportResourceFetcher.fetch
    )

    def recording_fetch(self, url, headers=None):
        requested_urls.append(url)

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

    pdf = service.render_report_pdf(context)

    assert requested_urls
    assert set(requested_urls) == {LOGO_URL}

    reader = PdfReader(BytesIO(pdf))

    assert len(reader.pages) == 1

    images = list(reader.pages[0].images)

    assert len(images) == 1
    assert images[0].image.size == (419, 545)


def test_invalid_context_is_rejected_before_resource_loading(
    service,
    context,
    monkeypatch,
):
    context["company"] = None

    def unexpected_fetcher(*args, **kwargs):
        pytest.fail(
            "Resources were loaded before context validation."
        )

    monkeypatch.setattr(
        asg_pdf_service,
        "RestrictedReportResourceFetcher",
        unexpected_fetcher,
    )

    with pytest.raises(AsgPdfRenderError):
        service.render_report_pdf(context)


def test_integrated_report_wraps_invalid_logo_error(
    service,
    context,
    monkeypatch,
    tmp_path,
):
    (tmp_path / "logo.png").write_bytes(
        b"invalid PNG"
    )

    monkeypatch.setattr(
        resources,
        "ASSETS_DIR",
        tmp_path,
    )

    with pytest.raises(
        AsgPdfRenderError,
        match="Unable to load corporate ASG report resources",
    ) as captured:
        service.render_report_pdf(context)

    assert isinstance(
        captured.value.__cause__,
        resources.ReportResourceError,
    )


def test_report_wraps_resource_initialization_failure(
    service,
    context,
    monkeypatch,
):
    def failing_fetcher(*args, **kwargs):
        raise RuntimeError(
            "Resource initialization failed."
        )

    monkeypatch.setattr(
        asg_pdf_service,
        "RestrictedReportResourceFetcher",
        failing_fetcher,
    )

    with pytest.raises(AsgPdfRenderError) as captured:
        service.render_report_pdf(context)

    assert isinstance(
        captured.value.__cause__,
        RuntimeError,
    )


def test_consecutive_reports_do_not_share_company_context(
    service,
    context,
):
    first_context = dict(
        context,
        company="Alpha Corporation",
    )

    second_context = dict(
        context,
        company="Beta Corporation",
    )

    first_pdf = service.render_report_pdf(
        first_context
    )

    second_pdf = service.render_report_pdf(
        second_context
    )

    first_page = PdfReader(
        BytesIO(first_pdf)
    ).pages[0]

    second_page = PdfReader(
        BytesIO(second_pdf)
    ).pages[0]

    def normalized_text(page):
        return " ".join(
            page.extract_text(
                extraction_mode="layout"
            ).split()
        )

    first_text = normalized_text(first_page)
    second_text = normalized_text(second_page)

    assert "Alpha Corporation" in first_text
    assert "Beta Corporation" not in first_text

    assert "Beta Corporation" in second_text
    assert "Alpha Corporation" not in second_text


def test_failed_report_does_not_contaminate_next_render(
    service,
    context,
):
    invalid = dict(
        context,
        company=None,
    )

    with pytest.raises(AsgPdfRenderError):
        service.render_report_pdf(invalid)

    pdf = service.render_report_pdf(context)

    reader = PdfReader(BytesIO(pdf))

    assert len(reader.pages) == 1
    assert reader.metadata.title == context["title"]
