from io import BytesIO
from types import MappingProxyType

import pytest

from jinja2 import UndefinedError
from pypdf import PdfReader

from app.services import asg_pdf_service
from app.services.asg_pdf_service import (
    AsgPdfRenderError,
    AsgPdfService,
    _deny_resource_fetch,
)


@pytest.fixture
def service():
    return AsgPdfService()


@pytest.fixture
def context():
    return {"title": "MetricASG corporate report"}


def test_service_renders_html(service, context):
    html = service.render_html(context)

    assert "<!DOCTYPE html>" in html
    assert '<html lang="es">' in html
    assert "<title>MetricASG corporate report</title>" in html


def test_service_preserves_unicode(service):
    html = service.render_html(
        {"title": "Evaluaci\u00f3n ambiental"}
    )

    assert "<title>Evaluaci\u00f3n ambiental</title>" in html


def test_service_escapes_html(service):
    html = service.render_html(
        {"title": "<strong>Protected</strong>"}
    )

    assert "<strong>Protected</strong>" not in html
    assert "&lt;strong&gt;Protected&lt;/strong&gt;" in html


def test_service_rejects_missing_required_context(service):
    with pytest.raises(AsgPdfRenderError) as captured:
        service.render_html({})

    assert isinstance(
        captured.value.__cause__,
        UndefinedError,
    )


def test_service_accepts_read_only_mapping(service, context):
    readonly_context = MappingProxyType(context)

    html = service.render_html(readonly_context)

    assert "<title>MetricASG corporate report</title>" in html


def test_service_does_not_modify_context(service, context):
    original = dict(context)

    service.render_html(context)

    assert context == original


def test_service_is_independent_of_working_directory(
    service,
    context,
    monkeypatch,
    tmp_path,
):
    monkeypatch.chdir(tmp_path)

    assert "MetricASG corporate report" in service.render_html(
        context
    )


def test_service_returns_pdf_bytes(service, context):
    pdf = service.render_pdf(context)

    assert isinstance(pdf, bytes)
    assert pdf.startswith(b"%PDF-")


def test_service_returns_readable_pdf(service, context):
    pdf = service.render_pdf(context)

    reader = PdfReader(BytesIO(pdf))

    assert len(reader.pages) == 1


def test_service_preserves_document_title(service, context):
    pdf = service.render_pdf(context)

    reader = PdfReader(BytesIO(pdf))

    assert reader.metadata.title == context["title"]


def test_service_preserves_unicode_document_title(service):
    pdf = service.render_pdf(
        {"title": "Evaluaci\u00f3n ASG"}
    )

    reader = PdfReader(BytesIO(pdf))

    assert reader.metadata.title == "Evaluaci\u00f3n ASG"


def test_service_generates_a4_pdf(service, context):
    pdf = service.render_pdf(context)

    reader = PdfReader(BytesIO(pdf))

    page = reader.pages[0]

    width_mm = float(page.mediabox.width) * 25.4 / 72
    height_mm = float(page.mediabox.height) * 25.4 / 72

    assert width_mm == pytest.approx(210, abs=0.1)
    assert height_mm == pytest.approx(297, abs=0.1)


def test_service_does_not_write_output_files(
    service,
    context,
    monkeypatch,
    tmp_path,
):
    monkeypatch.chdir(tmp_path)

    service.render_pdf(context)

    assert list(tmp_path.iterdir()) == []


def test_service_rejects_missing_context_before_pdf_render(
    service,
    monkeypatch,
):
    def unexpected_renderer(*args, **kwargs):
        pytest.fail("PDF renderer should not be called.")

    monkeypatch.setattr(
        asg_pdf_service,
        "HTML",
        unexpected_renderer,
    )

    with pytest.raises(AsgPdfRenderError):
        service.render_pdf({})


def test_service_wraps_renderer_failure(
    service,
    context,
    monkeypatch,
):
    def failing_renderer(*args, **kwargs):
        raise RuntimeError("Renderer failure")

    monkeypatch.setattr(
        asg_pdf_service,
        "HTML",
        failing_renderer,
    )

    with pytest.raises(AsgPdfRenderError) as captured:
        service.render_pdf(context)

    assert isinstance(
        captured.value.__cause__,
        RuntimeError,
    )


@pytest.mark.parametrize(
    "invalid_output",
    [None, b"", b"not a PDF"],
)
def test_service_rejects_invalid_pdf_output(
    service,
    context,
    monkeypatch,
    invalid_output,
):
    class InvalidRenderer:
        def __init__(self, *args, **kwargs):
            pass

        def write_pdf(self, **kwargs):
            return invalid_output

    monkeypatch.setattr(
        asg_pdf_service,
        "HTML",
        InvalidRenderer,
    )

    with pytest.raises(
        AsgPdfRenderError,
        match="Invalid corporate ASG PDF output",
    ):
        service.render_pdf(context)


@pytest.mark.parametrize(
    "url",
    [
        "http://example.invalid/image.png",
        "https://example.invalid/image.png",
        "ftp://example.invalid/image.png",
        "file:///etc/passwd",
        "data:text/plain,private",
    ],
)
def test_resource_fetcher_denies_requests(url):
    with pytest.raises(
        ValueError,
        match="PDF resource access is disabled",
    ):
        _deny_resource_fetch(url)


def test_renderer_uses_restricted_resource_fetcher(
    service,
    context,
    monkeypatch,
):
    calls = {}

    class RecordingRenderer:
        def __init__(self, **kwargs):
            calls.update(kwargs)

        def write_pdf(self, **kwargs):
            return b"%PDF-1.7\n"

    monkeypatch.setattr(
        asg_pdf_service,
        "HTML",
        RecordingRenderer,
    )

    service.render_pdf(context)

    assert calls["url_fetcher"] is _deny_resource_fetch
    assert "base_url" not in calls


def test_stylesheet_uses_restricted_resource_fetcher(
    service,
    context,
    monkeypatch,
):
    calls = {}
    original_css = asg_pdf_service.CSS

    def recording_css(**kwargs):
        calls.update(kwargs)
        return original_css(**kwargs)

    monkeypatch.setattr(
        asg_pdf_service,
        "CSS",
        recording_css,
    )

    service.render_pdf(context)

    assert calls["url_fetcher"] is _deny_resource_fetch
