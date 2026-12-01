from hashlib import sha256
from io import BytesIO
from pathlib import Path

import pytest

from PIL import Image
from pypdf import PdfReader

from app.reports.paths import ASSETS_DIR, STYLES_DIR
from app.services import asg_pdf_service
from app.services.asg_pdf_service import (
    AsgPdfRenderError,
    AsgPdfService,
    _deny_resource_fetch,
)


CSS_PATH = STYLES_DIR / "corporate.css"
LOGO_PATH = ASSETS_DIR / "logo.png"


@pytest.fixture
def service():
    return AsgPdfService()


@pytest.fixture
def css():
    return CSS_PATH.read_text(encoding="utf-8")


def test_corporate_stylesheet_exists():
    assert CSS_PATH.is_file()
    assert CSS_PATH.stat().st_size == 28720


def test_corporate_stylesheet_has_original_hash():
    assert sha256(CSS_PATH.read_bytes()).hexdigest() == (
        "2b1db1139a48258dc2480a183069b8868425a47d909631f194c7daf86adda0f2"
    )


@pytest.mark.parametrize(
    "color",
    [
        "#00245D",
        "#5D9732",
        "#315D91",
        "#334155",
        "#64748B",
        "#F1F5F9",
    ],
)
def test_corporate_stylesheet_contains_brand_colors(
    css,
    color,
):
    assert color.lower() in css.lower()


def test_corporate_stylesheet_uses_dejavu_sans(css):
    assert '"DejaVu Sans"' in css


def test_corporate_stylesheet_has_page_rules(css):
    assert "@page" in css
    assert "@page cover" in css
    assert "size: A4;" in css
    assert "margin: 23mm 18mm 22mm;" in css


def test_corporate_stylesheet_has_no_external_imports(css):
    normalized = css.lower()

    assert "@import" not in normalized
    assert "url(" not in normalized
    assert "http://" not in normalized
    assert "https://" not in normalized
    assert "file://" not in normalized


def test_corporate_logo_exists():
    assert LOGO_PATH.is_file()
    assert LOGO_PATH.stat().st_size == 14444


def test_corporate_logo_has_expected_hash():
    assert sha256(LOGO_PATH.read_bytes()).hexdigest() == (
        "4560b01f13c699cc39b24e4a8ac3b87284d20c379dbd387a1e3c301225a2f60a"
    )


def test_corporate_logo_is_valid_png():
    with Image.open(LOGO_PATH) as image:
        assert image.format == "PNG"
        assert image.size == (499, 499)

        image.verify()


def test_service_loads_complete_corporate_stylesheet(
    service,
    css,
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

    service.render_pdf({"title": "MetricASG"})

    assert calls["string"] == css
    assert calls["url_fetcher"] is _deny_resource_fetch


def test_service_handles_missing_stylesheet(
    service,
    monkeypatch,
    tmp_path,
):
    monkeypatch.setattr(
        asg_pdf_service,
        "STYLES_DIR",
        tmp_path,
    )

    with pytest.raises(AsgPdfRenderError) as captured:
        service.render_pdf({"title": "MetricASG"})

    assert isinstance(
        captured.value.__cause__,
        FileNotFoundError,
    )


def test_service_uses_resources_from_any_working_directory(
    service,
    monkeypatch,
    tmp_path,
):
    monkeypatch.chdir(tmp_path)

    assert Path.cwd() == tmp_path

    pdf = service.render_pdf({"title": "MetricASG"})

    assert pdf.startswith(b"%PDF-")
    assert list(tmp_path.iterdir()) == []


def test_corporate_styles_render_real_pdf_content(
    service,
    monkeypatch,
):
    html = """
    <!DOCTYPE html>
    <html lang="es">
    <head>
        <meta charset="utf-8">
        <title>MetricASG</title>
    </head>
    <body>
        <section class="report-section">
            <div class="section-accent"></div>
            <h1 class="section-title">MetricASG</h1>
            <p class="section-description">
                Corporate report
            </p>
        </section>
    </body>
    </html>
    """

    monkeypatch.setattr(
        service,
        "render_html",
        lambda context: html,
    )

    pdf = service.render_pdf({"title": "MetricASG"})

    reader = PdfReader(BytesIO(pdf))

    assert len(reader.pages) == 1

    page = reader.pages[0]

    plain = " ".join(page.extract_text().split())

    layout = " ".join(
        page.extract_text(
            extraction_mode="layout"
        ).split()
    )

    for expected in (
        "MetricASG",
        "Corporate report",
        "01 / 01",
    ):
        assert expected in plain or expected in layout

    assert float(page.mediabox.width) * 25.4 / 72 == (
        pytest.approx(210, abs=0.1)
    )

    assert float(page.mediabox.height) * 25.4 / 72 == (
        pytest.approx(297, abs=0.1)
    )
