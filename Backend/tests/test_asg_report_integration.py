from io import BytesIO
from types import MappingProxyType

import pytest

from pypdf import PdfReader

from app.reports import resources
from app.reports.resources import LOGO_URL, ReportResourceError
from app.services.asg_pdf_service import (
    AsgPdfRenderError,
    AsgPdfService,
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


def test_report_html_contains_integrated_cover(
    service,
    context,
):
    html = service.render_report_html(context)

    assert "<!DOCTYPE html>" in html
    assert '<main class="cover">' in html
    assert 'class="cover-background"' in html
    assert f'src="{LOGO_URL}"' in html
    assert "data:image/png;base64," not in html
    assert context["company"] in html


@pytest.mark.parametrize(
    "length,expected_class",
    [
        (1, ""),
        (55, ""),
        (56, "medium"),
        (100, "medium"),
        (101, "long"),
        (200, "long"),
    ],
)
def test_report_calculates_company_class(
    service,
    context,
    length,
    expected_class,
):
    context["company"] = "A" * length

    html = service.render_report_html(context)

    assert (
        f'class="company-name {expected_class}"'
        in html
    )


@pytest.mark.parametrize(
    "field",
    [
        "title",
        "company",
        "evaluation_id",
        "evaluation_date",
        "methodology",
        "generated_date",
        "year",
    ],
)
def test_report_rejects_missing_required_fields(
    service,
    context,
    field,
):
    context.pop(field)

    with pytest.raises(AsgPdfRenderError) as captured:
        service.render_report_html(context)

    assert isinstance(
        captured.value.__cause__,
        ValueError,
    )

    assert field in str(captured.value.__cause__)


@pytest.mark.parametrize(
    "invalid_company",
    [None, "", "   ", 123, True, []],
)
def test_report_rejects_invalid_company(
    service,
    context,
    invalid_company,
):
    context["company"] = invalid_company

    with pytest.raises(AsgPdfRenderError):
        service.render_report_html(context)


def test_report_handles_missing_optional_fields(
    service,
    context,
):
    context.pop("sector")
    context.pop("size")

    html = service.render_report_html(context)

    assert 'class="company-classification"' not in html


def test_report_normalizes_blank_optional_fields(
    service,
    context,
):
    context["sector"] = "   "
    context["size"] = ""

    html = service.render_report_html(context)

    assert 'class="company-classification"' not in html


def test_report_rejects_invalid_optional_field(
    service,
    context,
):
    context["sector"] = 123

    with pytest.raises(AsgPdfRenderError):
        service.render_report_html(context)


def test_report_does_not_modify_original_context(
    service,
    context,
):
    original = dict(context)

    service.render_report_html(context)

    assert context == original
    assert "company_class" not in context


def test_report_accepts_read_only_context(
    service,
    context,
):
    html = service.render_report_html(
        MappingProxyType(context)
    )

    assert context["company"] in html


def test_report_ignores_supplied_company_class(
    service,
    context,
):
    context["company_class"] = "arbitrary-css-class"

    html = service.render_report_html(context)

    assert "arbitrary-css-class" not in html
    assert 'class="company-name "' in html


def test_report_ignores_supplied_logo_reference(
    service,
    context,
):
    context["logo_data"] = "unauthorized"
    context["logo_url"] = "file:///private.png"

    html = service.render_report_html(context)

    assert f'src="{LOGO_URL}"' in html
    assert "file:///private.png" not in html
    assert "unauthorized" not in html


def test_report_escapes_company_html(
    service,
    context,
):
    context["company"] = '<img src="file:///private.png">'

    html = service.render_report_html(context)

    assert html.count("<img ") == 1
    assert "&lt;img" in html
    assert f'src="{LOGO_URL}"' in html


def test_report_generates_single_page_a4_pdf(
    service,
    context,
):
    pdf = service.render_report_pdf(context)

    assert isinstance(pdf, bytes)
    assert pdf.startswith(b"%PDF-")

    reader = PdfReader(BytesIO(pdf))

    assert len(reader.pages) == 1

    page = reader.pages[0]

    assert float(page.mediabox.width) * 25.4 / 72 == (
        pytest.approx(210, abs=0.1)
    )

    assert float(page.mediabox.height) * 25.4 / 72 == (
        pytest.approx(297, abs=0.1)
    )

    assert reader.metadata.title == context["title"]


def test_report_pdf_embeds_authorized_logo(
    service,
    context,
):
    pdf = service.render_report_pdf(context)

    reader = PdfReader(BytesIO(pdf))

    images = list(reader.pages[0].images)

    assert len(images) == 1
    assert images[0].image.size == (419, 545)


def test_report_pdf_preserves_cover_text(
    service,
    context,
):
    pdf = service.render_report_pdf(context)

    page = PdfReader(BytesIO(pdf)).pages[0]

    plain = " ".join(
        page.extract_text().split()
    )

    layout = " ".join(
        page.extract_text(
            extraction_mode="layout"
        ).split()
    )

    for expected in (
        context["company"],
        context["sector"],
        context["size"],
        context["evaluation_id"],
        context["evaluation_date"],
        context["methodology"],
        "Documento confidencial",
    ):
        assert (
            expected.casefold() in plain.casefold()
            or expected.casefold() in layout.casefold()
        ), expected


def test_report_cover_has_no_page_number(
    service,
    context,
):
    pdf = service.render_report_pdf(context)

    page = PdfReader(BytesIO(pdf)).pages[0]

    plain = " ".join(
        page.extract_text().split()
    )

    layout = " ".join(
        page.extract_text(
            extraction_mode="layout"
        ).split()
    )

    assert "01 / 01" not in plain
    assert "01 / 01" not in layout


def test_report_handles_missing_logo(
    service,
    context,
    monkeypatch,
    tmp_path,
):
    monkeypatch.setattr(
        resources,
        "ASSETS_DIR",
        tmp_path,
    )

    with pytest.raises(AsgPdfRenderError) as captured:
        service.render_report_pdf(context)

    assert isinstance(
        captured.value.__cause__,
        ReportResourceError,
    )


def test_report_generates_pdf_without_output_files(
    service,
    context,
    monkeypatch,
    tmp_path,
):
    monkeypatch.chdir(tmp_path)

    pdf = service.render_report_pdf(context)

    assert pdf.startswith(b"%PDF-")
    assert list(tmp_path.iterdir()) == []
