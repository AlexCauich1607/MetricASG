from html import escape
from xml.etree import ElementTree

import pytest

from jinja2 import (
    Environment,
    FileSystemLoader,
    StrictUndefined,
    UndefinedError,
    select_autoescape,
)

from app.reports.paths import TEMPLATES_DIR
from app.reports.resources import LOGO_URL


COVER_TEMPLATE = "components/cover.html"


@pytest.fixture
def cover_template():
    environment = Environment(
        loader=FileSystemLoader(str(TEMPLATES_DIR)),
        autoescape=select_autoescape(
            enabled_extensions=("html", "xml"),
            default_for_string=True,
            default=True,
        ),
        undefined=StrictUndefined,
    )

    return environment.get_template(
        COVER_TEMPLATE
    )


@pytest.fixture
def context():
    return {
        "company": "Empresa de demostraci\u00f3n",
        "company_class": "",
        "sector": "Servicios profesionales",
        "size": "Mediana empresa",
        "evaluation_id": "014",
        "evaluation_date": "28 de noviembre de 2026",
        "methodology": "MetricASG \u00b7 V1.0",
        "generated_date": "29 de noviembre de 2026",
        "year": "2026",
    }


def test_cover_renders_complete_document_metadata(
    cover_template,
    context,
):
    html = cover_template.render(context)

    for key in (
        "company",
        "sector",
        "size",
        "evaluation_id",
        "evaluation_date",
        "methodology",
        "generated_date",
        "year",
    ):
        assert context[key] in html

    assert '<main class="cover">' in html
    assert 'class="cover-footer"' in html
    assert "Documento confidencial" in html
    assert f'src="{LOGO_URL}"' in html
    assert "data:image/png;base64," not in html

    svg_start = html.index("<svg")
    svg_end = html.index("</svg>", svg_start) + len("</svg>")

    svg = ElementTree.fromstring(
        html[svg_start:svg_end]
    )

    assert svg.attrib["viewBox"] == "0 0 420 594"
    assert svg.attrib["width"] == "210mm"
    assert svg.attrib["height"] == "297mm"


@pytest.mark.parametrize(
    "company_class",
    ["", "medium", "long"],
)
def test_cover_supports_company_name_variants(
    cover_template,
    context,
    company_class,
):
    context["company_class"] = company_class

    html = cover_template.render(context)

    assert (
        f'class="company-name {company_class}"'
        in html
    )

    assert context["company"] in html


@pytest.mark.parametrize(
    "sector,size,expected",
    [
        (
            "Servicios profesionales",
            "Mediana empresa",
            "Servicios profesionales \u00b7 Mediana empresa",
        ),
        (
            "Servicios profesionales",
            None,
            "Servicios profesionales",
        ),
        (
            None,
            "Mediana empresa",
            "Mediana empresa",
        ),
        (
            None,
            None,
            None,
        ),
    ],
)
def test_cover_handles_optional_classification(
    cover_template,
    context,
    sector,
    size,
    expected,
):
    context["sector"] = sector
    context["size"] = size

    html = cover_template.render(context)

    if expected is None:
        assert 'class="company-classification"' not in html
    else:
        assert 'class="company-classification"' in html
        assert expected in html

    assert ">None<" not in html


def test_cover_escapes_dynamic_text(
    cover_template,
    context,
):
    payload = '<img src="file:///private.png">'

    for key in (
        "company",
        "sector",
        "size",
        "evaluation_id",
        "evaluation_date",
        "methodology",
        "generated_date",
        "year",
    ):
        context[key] = payload

    html = cover_template.render(context)

    assert payload not in html
    assert escape(payload, quote=False).split('"')[0] in html
    assert html.count("&lt;img") == 8
    assert html.count("<img ") == 1
    assert f'src="{LOGO_URL}"' in html


@pytest.mark.parametrize(
    "missing_key",
    [
        "company",
        "company_class",
        "sector",
        "size",
        "evaluation_id",
        "evaluation_date",
        "methodology",
        "generated_date",
        "year",
    ],
)
def test_cover_rejects_missing_required_context_keys(
    cover_template,
    context,
    missing_key,
):
    context.pop(missing_key)

    with pytest.raises(UndefinedError):
        cover_template.render(context)
