"""Render corporate ASG reports as PDF documents."""

from collections.abc import Mapping
from typing import Any

from jinja2 import (
    Environment,
    FileSystemLoader,
    StrictUndefined,
    select_autoescape,
)
from weasyprint import CSS, HTML

from app.reports.paths import (
    REPORT_TEMPLATE_NAME,
    STYLES_DIR,
    TEMPLATES_DIR,
)
from app.reports.resources import RestrictedReportResourceFetcher
from app.reports.sections import REPORT_SECTIONS
from app.reports.navigation import validate_report_navigation


CORPORATE_TEMPLATE_NAME = "corporate_report.html"
FULL_REPORT_TEMPLATE_NAME = "full_report.html"


class AsgPdfRenderError(RuntimeError):
    """Raised when a corporate PDF report cannot be rendered."""


def _deny_resource_fetch(url: str, *args, **kwargs):
    """Reject all resource requests during initial PDF rendering."""
    raise ValueError("PDF resource access is disabled.")


class AsgPdfService:
    """Render trusted report templates without database access."""

    def __init__(self) -> None:
        self._environment = Environment(
            loader=FileSystemLoader(str(TEMPLATES_DIR)),
            autoescape=select_autoescape(
                enabled_extensions=("html", "xml"),
                default_for_string=True,
                default=True,
            ),
            undefined=StrictUndefined,
        )

    def render_html(
        self,
        context: Mapping[str, Any],
    ) -> str:
        """Render the fixed corporate report template."""

        try:
            template = self._environment.get_template(
                REPORT_TEMPLATE_NAME
            )

            return template.render(dict(context))

        except Exception as error:
            raise AsgPdfRenderError(
                "Unable to render corporate ASG report HTML."
            ) from error

    def render_pdf(
        self,
        context: Mapping[str, Any],
    ) -> bytes:
        """Render an A4 PDF in memory."""

        html = self.render_html(context)

        return self._render_document(
            html,
            _deny_resource_fetch,
        )

    def _render_document(
        self,
        html: str,
        resource_fetcher,
    ) -> bytes:
        """Render HTML with a controlled resource policy."""

        try:
            css_content = (
                STYLES_DIR / "corporate.css"
            ).read_text(encoding="utf-8")

            if (
                'class="thematic-chart"' in html
                or 'class="thematic-indicator-detail"' in html
            ):
                css_content += chr(10) + (
                    STYLES_DIR / "thematic.css"
                ).read_text(encoding="utf-8")

            if 'id="asg-performance"' in html:
                css_content += chr(10) + (
                    STYLES_DIR / "pagination.css"
                ).read_text(encoding="utf-8")

            stylesheet = CSS(
                string=css_content,
                url_fetcher=resource_fetcher,
            )

            pdf = HTML(
                string=html,
                url_fetcher=resource_fetcher,
            ).write_pdf(
                stylesheets=[stylesheet],
            )

            if (
                not isinstance(pdf, bytes)
                or not pdf.startswith(b"%PDF-")
            ):
                raise AsgPdfRenderError(
                    "Invalid corporate ASG PDF output."
                )

            return pdf

        except AsgPdfRenderError:
            raise

        except Exception as error:
            raise AsgPdfRenderError(
                "Unable to generate corporate ASG report PDF."
            ) from error

    @staticmethod
    def _prepare_report_context(
        context: Mapping[str, Any],
    ) -> dict[str, Any]:
        """Validate and normalize corporate cover data."""

        prepared = dict(context)

        required_fields = (
            "title",
            "company",
            "evaluation_id",
            "evaluation_date",
            "methodology",
            "generated_date",
            "year",
        )

        for field in required_fields:
            value = prepared.get(field)

            if type(value) is not str or not value.strip():
                raise ValueError(
                    f"Invalid report field: {field}"
                )

            prepared[field] = value.strip()

        for field in ("sector", "size"):
            value = prepared.get(field)

            if value is not None and type(value) is not str:
                raise ValueError(
                    f"Invalid report field: {field}"
                )

            prepared[field] = (
                value.strip() or None
                if value is not None
                else None
            )

        company_length = len(prepared["company"])

        if company_length > 100:
            prepared["company_class"] = "long"
        elif company_length > 55:
            prepared["company_class"] = "medium"
        else:
            prepared["company_class"] = ""

        # Section metadata is owned by the report implementation.
        prepared["sections"] = REPORT_SECTIONS

        return prepared

    def render_report_html(
        self,
        context: Mapping[str, Any],
    ) -> str:
        """Render the corporate report with validated data."""

        try:
            prepared = self._prepare_report_context(context)

            template = self._environment.get_template(
                CORPORATE_TEMPLATE_NAME
            )

            html = template.render(prepared)

            validate_report_navigation(html)

            return html

        except Exception as error:
            raise AsgPdfRenderError(
                "Unable to render corporate ASG report HTML."
            ) from error

    def render_report_pdf(
        self,
        context: Mapping[str, Any],
    ) -> bytes:
        """Generate the corporate report as an in-memory PDF."""

        html = self.render_report_html(context)

        try:
            resource_fetcher = RestrictedReportResourceFetcher()

        except Exception as error:
            raise AsgPdfRenderError(
                "Unable to load corporate ASG report resources."
            ) from error

        return self._render_document(
            html,
            resource_fetcher,
        )

    def render_full_report_pdf(
        self,
        context: Mapping[str, Any],
    ) -> bytes:
        """Render the complete corporate report."""

        try:
            prepared = self._prepare_report_context(context)

            template = self._environment.get_template(
                FULL_REPORT_TEMPLATE_NAME
            )

            html = template.render(prepared)

            validate_report_navigation(html)

            resource_fetcher = RestrictedReportResourceFetcher()

            return self._render_document(
                html,
                resource_fetcher,
            )

        except AsgPdfRenderError:
            raise

        except Exception as error:
            raise AsgPdfRenderError(
                "Unable to generate full corporate ASG report."
            ) from error
