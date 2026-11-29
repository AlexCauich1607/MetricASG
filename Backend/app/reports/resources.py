"""Restricted resources for corporate ASG PDF reports."""

from weasyprint.urls import URLFetcher, URLFetcherResponse

from app.reports.paths import ASSETS_DIR


LOGO_URL = "metricasg://assets/logo.png"

PNG_SIGNATURE = b"\x89PNG\r\n\x1a\n"


class ReportResourceError(ValueError):
    """Raised when a report resource cannot be loaded."""


class RestrictedReportResourceFetcher(URLFetcher):
    """Allow only the fixed corporate logo.

    No request is delegated to the default URL fetcher.
    No filesystem path is derived from a requested URL.
    """

    def __init__(self) -> None:
        super().__init__()

        logo_path = ASSETS_DIR / "logo.png"

        try:
            self._logo_bytes = logo_path.read_bytes()
        except OSError as error:
            raise ReportResourceError(
                "Corporate report logo is unavailable."
            ) from error

        if not self._logo_bytes.startswith(PNG_SIGNATURE):
            raise ReportResourceError(
                "Invalid corporate report logo."
            )

    def fetch(self, url, headers=None):
        """Return the corporate PNG or deny the resource request."""

        if url != LOGO_URL:
            raise ReportResourceError(
                "Unauthorized report resource."
            )

        return URLFetcherResponse(
            url=LOGO_URL,
            body=self._logo_bytes,
            headers={
                "Content-Type": "image/png",
                "Content-Length": str(len(self._logo_bytes)),
            },
            status=200,
        )
