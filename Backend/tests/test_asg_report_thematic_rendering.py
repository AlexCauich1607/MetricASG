
from copy import deepcopy

from jinja2 import (
    Environment,
    FileSystemLoader,
    StrictUndefined,
    select_autoescape,
)

from app.reports.paths import TEMPLATES_DIR
from app.reports.presentation import build_context
from app.reports.navigation import validate_report_navigation
from app.services.asg_pdf_service import AsgPdfService

from tests.test_asg_report_content import sample
from tests.test_asg_report_thematic_context import (
    enriched_sample,
)


def context(data=None):
    result = build_context(
        enriched_sample() if data is None else data
    )

    result.update(
        title="Reporte corporativo ASG",
        company="Test company",
        evaluation_id="001",
        evaluation_date="29/11/2026",
        methodology="Test methodology 1.0",
        generated_date="29/11/2026",
        year="2026",
        sector=None,
        size=None,
    )

    return result


def environment():
    return Environment(
        loader=FileSystemLoader(str(TEMPLATES_DIR)),
        undefined=StrictUndefined,
        autoescape=select_autoescape(("html", "xml")),
    )


def render_partial(name, prepared=None):
    prepared = context() if prepared is None else prepared

    return environment().get_template(
        f"components/{name}.html"
    ).render(
        detail=prepared["ambit_details"][0],
        method_notes=prepared["method_notes"],
    )


def render_full(prepared=None):
    prepared = context() if prepared is None else prepared

    service = AsgPdfService()

    return environment().get_template(
        "full_report.html"
    ).render(
        service._prepare_report_context(prepared)
    )


def test_templates_compile():
    env = environment()

    for name in (
        "full_report.html",
        "components/thematic_chart.html",
        "components/thematic_indicator_detail.html",
    ):
        env.get_template(name)


def test_thematic_chart_contains_vector_bars():
    html = render_partial("thematic_chart")

    assert 'class="thematic-vector-bar"' in html
    assert 'width="180.0"' in html
    assert "9.00" in html
    assert "Water" in html


def test_thematic_chart_distinguishes_missing_scores():
    html = render_partial("thematic_chart")

    assert html.count("Sin datos") == 2
    assert html.count('class="thematic-vector-bar"') == 1


def test_zero_score_has_valid_vector_bar():
    prepared = context()

    component = prepared["ambit_details"][0][
        "thematic_components"
    ][0]

    component["score"] = 0
    component["bar_width"] = 0

    html = render_partial(
        "thematic_chart",
        prepared,
    )

    assert "0.00" in html
    assert 'width="0"' in html


def test_component_order_is_preserved():
    html = render_partial("thematic_chart")

    assert html.index("Water") < html.index("Empty")
    assert html.index("Empty") < html.index("Missing")


def test_thematic_detail_preserves_original_codes():
    html = render_partial("thematic_indicator_detail")

    for code in ("A01", "A02", "A03", "A04"):
        assert code in html


def test_thematic_detail_preserves_registered_answers():
    html = render_partial("thematic_indicator_detail")

    assert "Water efficiency" in html
    assert "Water management question" in html
    assert "Selected answer" in html


def test_thematic_detail_renders_unassigned_indicators():
    html = render_partial("thematic_indicator_detail")

    assert "Sin componente" in html
    assert "A03" in html


def test_thematic_detail_renders_empty_and_missing():
    html = render_partial("thematic_indicator_detail")

    assert "Este componente no tiene indicadores" in html
    assert "N/D" in html
    assert "A04" in html


def test_untrusted_text_is_escaped():
    prepared = context()

    component = prepared["ambit_details"][0][
        "thematic_components"
    ][0]

    component["name"] = "<script>alert(1)</script>"

    component["indicators"][0][
        "answer_text"
    ] = "<img src='file:///restricted'>"

    chart = render_partial(
        "thematic_chart",
        prepared,
    )

    detail = render_partial(
        "thematic_indicator_detail",
        prepared,
    )

    assert "<script>" not in chart
    assert "&lt;script&gt;" in chart

    assert "<img" not in detail
    assert "&lt;img" in detail


def test_full_report_legacy_has_no_thematic_sections():
    html = render_full(context(sample()))

    assert 'class="thematic-chart"' not in html
    assert 'class="thematic-indicator-detail"' not in html

    validate_report_navigation(html)


def test_full_report_enriched_has_valid_navigation():
    html = render_full()

    assert html.count('class="thematic-chart"') == 1

    assert html.count(
        'class="thematic-indicator-detail"'
    ) == 1

    assert html.count(
        'id="indicator-detail-A"'
    ) == 1

    assert html.count(
        'id="ambit-performance-A"'
    ) == 1

    validate_report_navigation(html)


def test_missing_indicators_do_not_break_navigation():
    prepared = context()

    prepared["ambit_details"][0]["indicators"] = []

    html = render_full(prepared)

    assert 'href="#indicator-detail-A"' in html
    assert 'id="indicator-detail-A"' in html

    validate_report_navigation(html)


def test_render_full_enriched_pdf():
    pdf = AsgPdfService().render_full_report_pdf(
        context()
    )

    assert pdf.startswith(b"%PDF-")
    assert len(pdf) > 10000


def test_render_full_traditional_pdf():
    pdf = AsgPdfService().render_full_report_pdf(
        context(sample())
    )

    assert pdf.startswith(b"%PDF-")
    assert len(pdf) > 10000

def test_thematic_stylesheet_is_independent():
    from app.reports.paths import STYLES_DIR

    corporate = (
        STYLES_DIR / "corporate.css"
    ).read_text(encoding="utf-8")

    thematic = (
        STYLES_DIR / "thematic.css"
    ).read_text(encoding="utf-8")

    assert ".thematic-chart" not in corporate
    assert ".thematic-chart" in thematic
    assert ".thematic-detail-table" in thematic
    assert ".thematic-answer" in thematic


def test_original_corporate_stylesheet_is_preserved():
    from hashlib import sha256
    from app.reports.paths import STYLES_DIR

    content = (
        STYLES_DIR / "corporate.css"
    ).read_bytes()

    assert len(content) == 28720

    assert sha256(content).hexdigest() == (
        "2b1db1139a48258dc2480a183069b886"
        "8425a47d909631f194c7daf86adda0f2"
    )


def test_renderer_loads_stylesheets_conditionally(monkeypatch):
    from app.services import asg_pdf_service
    from app.reports.paths import STYLES_DIR

    corporate = (
        STYLES_DIR / "corporate.css"
    ).read_text(encoding="utf-8")

    thematic = (
        STYLES_DIR / "thematic.css"
    ).read_text(encoding="utf-8")

    loaded = []
    rendered = []

    def fake_css(*args, **kwargs):
        token = object()
        loaded.append((token, kwargs))
        return token

    class FakeHTML:

        def __init__(self, *args, **kwargs):
            pass

        def write_pdf(self, **kwargs):
            rendered.append(kwargs["stylesheets"])
            return b"%PDF-test"

    monkeypatch.setattr(
        asg_pdf_service,
        "CSS",
        fake_css,
    )

    monkeypatch.setattr(
        asg_pdf_service,
        "HTML",
        FakeHTML,
    )

    fetcher = object()
    service = AsgPdfService()

    # Traditional report: exact original stylesheet.

    assert service._render_document(
        "<html></html>",
        fetcher,
    ) == b"%PDF-test"

    assert len(loaded) == 1

    assert loaded[0][1]["string"] == corporate
    assert loaded[0][1]["url_fetcher"] is fetcher
    assert rendered == [[loaded[0][0]]]

    loaded.clear()
    rendered.clear()

    # Enriched report: both stylesheets, one CSS call.

    assert service._render_document(
        '<div class="thematic-chart"></div>',
        fetcher,
    ) == b"%PDF-test"

    assert len(loaded) == 1

    assert loaded[0][1]["string"] == (
        corporate + chr(10) + thematic
    )

    assert loaded[0][1]["url_fetcher"] is fetcher
    assert rendered == [[loaded[0][0]]]

def test_short_thematic_content_keeps_table_layout():
    html = render_partial("thematic_indicator_detail")

    assert "thematic-detail-table" in html
    assert 'class="thematic-reading-group"' not in html


def test_long_answer_uses_fragmentable_reading_layout():
    prepared = context()

    indicator = prepared["ambit_details"][0][
        "thematic_components"
    ][0]["indicators"][0]

    indicator["answer_text"] = (
        "Long editorial answer. " * 150
        + "FINAL_LONG_ANSWER_060B"
    )

    html = render_partial(
        "thematic_indicator_detail",
        prepared,
    )

    assert 'class="thematic-reading-group"' in html
    assert 'class="thematic-reading-indicator"' in html
    assert "FINAL_LONG_ANSWER_060B" in html
    assert indicator["answer_text"] in html
    assert "A01" in html
    assert "8.00" in html


def test_long_description_uses_reading_layout():
    prepared = context()

    component = prepared["ambit_details"][0][
        "thematic_components"
    ][0]

    component["description"] = (
        "Long description. " * 100
        + "FINAL_DESCRIPTION_060B"
    )

    html = render_partial(
        "thematic_indicator_detail",
        prepared,
    )

    assert 'class="thematic-reading-group"' in html
    assert "FINAL_DESCRIPTION_060B" in html
    assert component["description"] in html


def test_thematic_detail_has_one_index_link():
    html = render_partial("thematic_indicator_detail")

    assert html.count('href="#report-index"') == 1
    assert 'href="#ambit-performance-A"' in html
    assert 'href="#asg-performance"' in html


def test_chart_uses_singular_indicator_label():
    html = render_partial("thematic_chart")

    assert "indicador respondido" in html
    assert "indicador sin componente asociado." in html


def test_chart_distinguishes_graph_and_methodology_scale():
    html = render_partial("thematic_chart")

    assert "Eje gr&aacute;fico: 0 a 10" in html
    assert "Escala metodol&oacute;gica documentada:" in html


def test_long_content_generates_pdf():
    prepared = context()

    component = prepared["ambit_details"][0][
        "thematic_components"
    ][0]

    component["description"] = (
        "Long component description. " * 100
    )

    component["indicators"][0]["answer_text"] = (
        "Long indicator answer. " * 200
        + "FINAL_LONG_ANSWER_060B"
    )

    pdf = AsgPdfService().render_full_report_pdf(
        prepared
    )

    assert pdf.startswith(b"%PDF-")
    assert len(pdf) > 10000


def test_renderer_loads_pagination_for_full_reports(monkeypatch):
    from app.services import asg_pdf_service
    from app.reports.paths import STYLES_DIR

    loaded = []

    def fake_css(*args, **kwargs):
        loaded.append(kwargs)
        return object()

    class FakeHTML:

        def __init__(self, *args, **kwargs):
            pass

        def write_pdf(self, **kwargs):
            return b"%PDF-test"

    monkeypatch.setattr(
        asg_pdf_service, "CSS", fake_css
    )

    monkeypatch.setattr(
        asg_pdf_service, "HTML", FakeHTML
    )

    fetcher = object()

    AsgPdfService()._render_document(
        '<section id="asg-performance"></section>',
        fetcher,
    )

    assert len(loaded) == 1

    corporate = (
        STYLES_DIR / "corporate.css"
    ).read_text(encoding="utf-8")

    pagination = (
        STYLES_DIR / "pagination.css"
    ).read_text(encoding="utf-8")

    assert loaded[0]["string"] == (
        corporate + chr(10) + pagination
    )

    assert loaded[0]["url_fetcher"] is fetcher

def navigation_only_page(text):
    import re
    import unicodedata

    normalized = unicodedata.normalize(
        "NFKD", text.casefold()
    )

    normalized = "".join(
        char for char in normalized
        if not unicodedata.combining(char)
    )

    normalized = " ".join(normalized.split())

    phrases = (
        "volver al desempeno del ambito",
        "consultar detalle de indicadores",
        "desempeno asg general",
        "volver al desempeno asg",
        "volver al indice",
        "reporte corporativo asg",
        "documento confidencial",
        "metricasg",
    )

    for phrase in phrases:
        normalized = normalized.replace(phrase, "")

    normalized = re.sub(
        r"\d+\s*/\s*\d+", "", normalized
    )

    normalized = re.sub(
        r"[\s\u00b7|]+", "", normalized
    )

    return not normalized


def test_navigation_only_page_detector():

    text = (
        "Volver al \u00edndice\n"
        "MetricASG REPORTE CORPORATIVO ASG\n"
        "MetricASG \u00b7 Documento confidencial 06 / 19"
    )

    assert navigation_only_page(text)

    assert navigation_only_page(
        text.upper()
    )

    assert navigation_only_page(
        "Volver al \u00edndice\n"
        "MetricASG\n"
        "Documento confidencial\n"
        "6/19"
    )

    assert not navigation_only_page(
        text + "\nIndicador A01: 8.00"
    )


def test_no_navigation_only_pages_in_full_reports():
    from io import BytesIO
    from pypdf import PdfReader
    from tests.test_asg_report_content import sample

    service = AsgPdfService()

    for prepared in (context(sample()), context()):

        pdf = service.render_full_report_pdf(prepared)

        reader = PdfReader(BytesIO(pdf))

        isolated = [
            number
            for number, page in enumerate(reader.pages, 1)
            if navigation_only_page(
                page.extract_text() or ""
            )
        ]

        assert not isolated, (
            f"Navigation-only pages: {isolated}"
        )

def test_titles_only_uses_individual_detail_without_grouping():
    from tests.test_asg_report_thematic_context import (
        titles_only_sample,
    )

    prepared = context(titles_only_sample())

    html = render_full(prepared)

    assert 'class="thematic-chart"' not in html
    assert 'class="thematic-indicator-detail"' in html

    partial = render_partial(
        "thematic_indicator_detail",
        prepared,
    )

    assert "Water efficiency" in partial
    assert "Water management question" in partial
    assert "Selected answer" in partial
    assert "Sin componente" not in partial
    assert 'class="thematic-group-header"' not in partial
    assert 'class="thematic-group-score"' not in partial

    validate_report_navigation(html)


def test_titles_only_generates_pdf_without_isolated_pages():
    from io import BytesIO
    from pypdf import PdfReader
    from tests.test_asg_report_thematic_context import (
        titles_only_sample,
    )

    prepared = context(titles_only_sample())

    pdf = AsgPdfService().render_full_report_pdf(prepared)

    reader = PdfReader(BytesIO(pdf))

    texts = [
        page.extract_text() or ""
        for page in reader.pages
    ]

    combined = " ".join(" ".join(texts).split())

    assert "Water efficiency" in combined
    assert "Water management question" in combined
    assert "Selected answer" in combined

    assert "Desempe" in combined

    assert not any(
        navigation_only_page(text)
        for text in texts
    )


def test_titles_only_long_answer_uses_reading_layout():
    from tests.test_asg_report_thematic_context import (
        titles_only_sample,
    )

    data = titles_only_sample()

    answer = (
        "Long answer for an independent indicator. " * 100
        + "FINAL_INDEPENDENT_060B"
    )

    data["ambits"][0]["unassigned_indicators"][0][
        "answer_text"
    ] = answer

    prepared = context(data)

    partial = render_partial(
        "thematic_indicator_detail",
        prepared,
    )

    assert 'class="thematic-reading-group"' in partial
    assert 'class="thematic-reading-header"' not in partial
    assert "FINAL_INDEPENDENT_060B" in partial
    assert answer in partial


def test_titles_only_loads_thematic_styles(monkeypatch):
    from app.services import asg_pdf_service
    from app.reports.paths import STYLES_DIR

    loaded = []

    def fake_css(*args, **kwargs):
        loaded.append(kwargs["string"])
        return object()

    class FakeHTML:

        def __init__(self, *args, **kwargs):
            pass

        def write_pdf(self, **kwargs):
            return b"%PDF-test"

    monkeypatch.setattr(asg_pdf_service, "CSS", fake_css)
    monkeypatch.setattr(asg_pdf_service, "HTML", FakeHTML)

    AsgPdfService()._render_document(
        '<div class="thematic-indicator-detail"></div>',
        object(),
    )

    corporate = (
        STYLES_DIR / "corporate.css"
    ).read_text(encoding="utf-8")

    thematic = (
        STYLES_DIR / "thematic.css"
    ).read_text(encoding="utf-8")

    assert loaded == [
        corporate + chr(10) + thematic
    ]
