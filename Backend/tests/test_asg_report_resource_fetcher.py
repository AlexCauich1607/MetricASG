from io import BytesIO

import pytest

from PIL import Image
from pypdf import PdfReader
from weasyprint import HTML

from app.reports import resources
from app.reports.paths import ASSETS_DIR
from app.reports.resources import (
    LOGO_URL,
    ReportResourceError,
    RestrictedReportResourceFetcher,
)


@pytest.fixture
def fetcher():
    return RestrictedReportResourceFetcher()


def test_logo_url_is_fixed():
    assert LOGO_URL == "metricasg://assets/logo.png"


def test_fetcher_loads_original_logo(fetcher):
    response = fetcher.fetch(LOGO_URL)

    assert response.read() == (
        ASSETS_DIR / "logo.png"
    ).read_bytes()


def test_fetcher_returns_valid_png(fetcher):
    response = fetcher.fetch(LOGO_URL)

    with Image.open(BytesIO(response.read())) as image:
        assert image.format == "PNG"
        assert image.size == (419, 545)
        image.verify()


def test_fetcher_supports_repeated_requests(fetcher):
    first = fetcher.fetch(LOGO_URL).read()
    second = fetcher.fetch(LOGO_URL).read()

    assert first == second
    assert first


@pytest.mark.parametrize(
    "url",
    [
        "http://example.invalid/logo.png",
        "https://example.invalid/logo.png",
        "ftp://example.invalid/logo.png",
        "file:///etc/passwd",
        "file:///code/app/reports/assets/logo.png",
        "data:image/png;base64,AAAA",
        "data:text/plain,private",
        "metricasg://assets/other.png",
        "metricasg://assets/../logo.png",
        "metricasg://assets/%2e%2e/logo.png",
        "metricasg://assets/logo.png?version=1",
        "metricasg://assets/logo.png#fragment",
        "metricasg://other/logo.png",
        "metricasg://assets/LOGO.PNG",
        "logo.png",
        "",
    ],
)
def test_fetcher_rejects_unauthorized_resources(
    fetcher,
    url,
):
    with pytest.raises(
        ReportResourceError,
        match="Unauthorized report resource",
    ):
        fetcher.fetch(url)


def test_fetcher_rejects_missing_logo(
    monkeypatch,
    tmp_path,
):
    monkeypatch.setattr(
        resources,
        "ASSETS_DIR",
        tmp_path,
    )

    with pytest.raises(
        ReportResourceError,
        match="Corporate report logo is unavailable",
    ) as captured:
        RestrictedReportResourceFetcher()

    assert isinstance(
        captured.value.__cause__,
        FileNotFoundError,
    )


def test_fetcher_rejects_invalid_png(
    monkeypatch,
    tmp_path,
):
    (tmp_path / "logo.png").write_bytes(
        b"invalid image"
    )

    monkeypatch.setattr(
        resources,
        "ASSETS_DIR",
        tmp_path,
    )

    with pytest.raises(
        ReportResourceError,
        match="Invalid corporate report logo",
    ):
        RestrictedReportResourceFetcher()


def test_fetcher_is_independent_of_working_directory(
    monkeypatch,
    tmp_path,
):
    monkeypatch.chdir(tmp_path)

    fetcher = RestrictedReportResourceFetcher()

    assert fetcher.fetch(LOGO_URL).read() == (
        ASSETS_DIR / "logo.png"
    ).read_bytes()


def test_fetcher_does_not_delegate_external_requests(
    fetcher,
    monkeypatch,
):
    def unexpected_fetch(*args, **kwargs):
        pytest.fail("Default resource fetcher was called.")

    monkeypatch.setattr(
        resources.URLFetcher,
        "fetch",
        unexpected_fetch,
    )

    with pytest.raises(ReportResourceError):
        fetcher.fetch(
            "https://example.invalid/private"
        )


def test_weasyprint_embeds_authorized_logo(fetcher):
    html = f"""
    <!DOCTYPE html>
    <html>
    <body>
        <img src="{LOGO_URL}"
             style="width:40mm"
             alt="MetricASG">
    </body>
    </html>
    """

    pdf = HTML(
        string=html,
        url_fetcher=fetcher,
    ).write_pdf()

    reader = PdfReader(BytesIO(pdf))

    assert len(reader.pages) == 1

    images = list(reader.pages[0].images)

    assert len(images) == 1
    assert images[0].image.size == (419, 545)


def test_weasyprint_does_not_embed_unauthorized_file(
    fetcher,
    tmp_path,
):
    private_image = tmp_path / "private.png"

    Image.new(
        "RGB",
        (35, 35),
        "red",
    ).save(private_image)

    html = f"""
    <!DOCTYPE html>
    <html>
    <body>
        <img src="{private_image.as_uri()}"
             alt="Blocked resource">
    </body>
    </html>
    """

    pdf = HTML(
        string=html,
        url_fetcher=fetcher,
    ).write_pdf()

    reader = PdfReader(BytesIO(pdf))

    assert len(reader.pages) == 1
    assert len(reader.pages[0].images) == 0
