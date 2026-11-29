# HU-060A - Corporate ASG PDF report

## Validation record

- Validation date: 2026-11-29
- Branch: feat/HU-060A-corporate-pdf-report
- PDF engine: WeasyPrint 70.0
- Template engine: Jinja2 3.1.6
- Test database: metricasg_test_db

## Implementation

- Server-side corporate PDF generation.
- Integration with persisted evaluation results.
- Dynamic pagination and internal navigation.
- Corporate report sections and visual components.
- Historical results, benchmark and improvement actions.
- Role-based access to AI recommendations.
- Authenticated PDF download endpoint.
- Angular Blob-based download.
- Cancellation when the evaluation context changes.
- Duplicate download prevention.
- Object URL cleanup.

## Endpoint

GET /api/evaluations/{evaluation_id}/report/pdf

Successful responses include:

- Content-Type: application/pdf
- Content-Disposition: attachment
- Cache-Control: private, no-store
- X-Content-Type-Options: nosniff

## Automated validation

| Validation | Result |
| --- | --- |
| Python syntax | Passed |
| TypeScript application | Passed |
| TypeScript tests | Passed |
| Targeted frontend tests | 106 passed |
| PDF endpoint integration tests | 13 passed |
| Full backend regression | 1418 passed |
| Full frontend regression | 1178 passed |
| Total full regression tests | 2596 passed |
| Failed regression tests | 0 |
| Angular production build | Passed |
| Git diff check | Passed |

Targeted tests are included in the full regression totals.

## Backend regression

- Test execution: 278.21 seconds.
- Total process: 290.76 seconds.
- Warnings: 485.
- Exit code: 0.
- Tests executed against the isolated test database.

## Frontend regression

- Total process: 68.49 seconds.
- Exit code: 0.
- Browser: ChromeHeadless.

## Production build

- Total process: 43.43 seconds.
- Initial bundle: 861.05 kB.
- Estimated initial transfer: 185.21 kB.
- Results lazy chunk: 726.38 kB.
- Exit code: 0.

## PDF endpoint integration

Validated scenarios:

- Missing or invalid authentication.
- Downloads by all four company roles.
- Cross-company access rejection.
- Inactive membership rejection.
- Inactive company rejection.
- Inactive user rejection.
- Missing evaluation rejection.
- Draft evaluation rejection.
- Controlled rendering failure.
- PDF response integrity and headers.
- Recommendation visibility by role.
- Absence of database write operations during download.

Role-based download test durations ranged from
4.77 to 5.92 seconds in the targeted integration run.

These durations include test operations and are not
isolated PDF rendering benchmarks.

## Pagination and navigation

Automated regression includes:

- Fixed reports of up to 101 pages.
- Continuous content pagination.
- Repeated table headers.
- Independent page counters.
- Dynamic index and physical destinations.
- Internal report navigation.

## Manual acceptance

The developer confirmed that the manual validation
checklist passed, including PDF download and visual
verification through the MetricASG interface.

The downloaded document was not attached to this
validation record for independent visual inspection.

## Runtime environment

The backend Docker image was rebuilt to include
WeasyPrint and its native dependencies.

A PDF rendering smoke test passed before recreating
the API container.

The existing PostgreSQL container and persistent
volumes were retained.

## Known technical observations

- SQLAlchemy legacy API and relationship warnings.
- Pydantic and AnyIO deprecation warnings.
- Angular bundle and stylesheet budget warnings.
- CommonJS dependencies in legacy PDF utilities.
- Frontend test logs involving HTTP requests and icons.
- Angular NG0956 warning.
- Docker Compose obsolete version warning.
- Existing Docker orphan container warning.
- LF/CRLF working-copy warnings.

These observations did not prevent the recorded
validation commands from completing successfully.

The legacy client-side PDF implementation remains
in the repository. Its removal requires a separate
dependency and usage review.

## Validation conclusion

All executed automated regression suites passed.
The production build completed successfully.
Manual acceptance was confirmed by the developer.

HU-060A is ready for final code review and Git
integration, subject to pull request validation.
