"""Validate internal navigation in corporate report HTML."""

from collections import Counter
from html.parser import HTMLParser

from app.reports.sections import REPORT_SECTIONS


INDEX_ID = "report-index"

EXPECTED_TARGETS = tuple(
    f"#{section.id}"
    for section in REPORT_SECTIONS
)


class ReportNavigationError(ValueError):
    """Invalid corporate report navigation."""


class ReportNavigationParser(HTMLParser):
    """Collect IDs, internal links and index counter targets."""

    def __init__(self):
        super().__init__(convert_charrefs=True)

        self.ids = Counter()
        self.internal_links = []
        self.index_links = []
        self.counter_targets = []
        self.index_sections = 0
        self._sections = []

    @property
    def inside_index(self):
        return any(self._sections)

    def handle_starttag(self, tag, attrs):

        attrs = dict(attrs)

        element_id = attrs.get("id")
        classes = (attrs.get("class") or "").split()

        if "id" in attrs:

            if not element_id or not element_id.strip():
                raise ReportNavigationError(
                    "Empty report identifier."
                )

            self.ids[element_id] += 1

        if tag == "section":

            is_index = (
                element_id == INDEX_ID
                and "toc" in classes
            )

            self._sections.append(is_index)

            if is_index:
                self.index_sections += 1

        if tag == "a" and "href" in attrs:

            href = attrs["href"] or ""

            if href.startswith("#"):
                self.internal_links.append(href)

            if self.inside_index:
                self.index_links.append(href)

        if "toc-page" in classes:

            self.counter_targets.append(
                attrs.get("href")
            )

    def handle_endtag(self, tag):

        if tag == "section" and self._sections:
            self._sections.pop()


def validate_report_navigation(html: str) -> None:
    """Reject duplicate IDs and unresolved internal references."""

    parser = ReportNavigationParser()

    parser.feed(html)
    parser.close()

    if parser._sections:
        raise ReportNavigationError(
            "Unclosed report section."
        )

    duplicates = [
        element_id
        for element_id, count in parser.ids.items()
        if count > 1
    ]

    if duplicates:
        raise ReportNavigationError(
            "Duplicate report identifiers."
        )

    for href in parser.internal_links:

        target = href[1:]

        if not target or parser.ids[target] != 1:
            raise ReportNavigationError(
                "Unresolved internal report link."
            )

    has_index = INDEX_ID in parser.ids

    if not has_index:

        if parser.counter_targets:
            raise ReportNavigationError(
                "Index counters without report index."
            )

        return

    if parser.index_sections != 1:
        raise ReportNavigationError(
            "Invalid report index structure."
        )

    if tuple(parser.index_links) != EXPECTED_TARGETS:
        raise ReportNavigationError(
            "Invalid report index links."
        )

    if tuple(parser.counter_targets) != EXPECTED_TARGETS:
        raise ReportNavigationError(
            "Invalid report index counter targets."
        )

    for section in REPORT_SECTIONS:

        if parser.ids[section.id] != 1:
            raise ReportNavigationError(
                "Missing canonical report destination."
            )
