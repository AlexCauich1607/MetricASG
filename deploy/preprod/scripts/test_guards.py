from urllib.parse import urlsplit


def validate_database_url_structure(url: str, expected_user: str, expected_db: str) -> None:
    parts = urlsplit(url)
    if parts.scheme not in {"postgresql", "postgresql+psycopg2"}:
        raise ValueError(f"Invalid scheme: {parts.scheme}")
    if parts.hostname != "db":
        raise ValueError(f"Invalid host: {parts.hostname}")
    if parts.port != 5432:
        raise ValueError(f"Invalid port: {parts.port}")
    if parts.username != expected_user:
        raise ValueError("Username mismatch")
    if not parts.password:
        raise ValueError("Empty password")
    if parts.path != f"/{expected_db}":
        raise ValueError(f"Invalid db path: {parts.path}")
    if parts.query or parts.fragment:
        raise ValueError("Query or fragment not allowed")


def run_tests() -> None:
    # Positive
    validate_database_url_structure(
        "postgresql://metricasg_app:StrongSynthPass!@db:5432/metricasg_preprod_local",
        "metricasg_app",
        "metricasg_preprod_local",
    )

    # Negative cases
    negatives = [
        ("sqlite:///test.db", "metricasg_app", "metricasg_preprod_local"),
        ("postgresql://metricasg_app:Pass@localhost:5432/metricasg_preprod_local", "metricasg_app", "metricasg_preprod_local"),
        ("postgresql://metricasg_app:Pass@db:5433/metricasg_preprod_local", "metricasg_app", "metricasg_preprod_local"),
        ("postgresql://metricasg_pg_admin:Pass@db:5432/metricasg_preprod_local", "metricasg_app", "metricasg_preprod_local"),
        ("postgresql://metricasg_app:Pass@db:5432/metricasg_db", "metricasg_app", "metricasg_preprod_local"),
        ("postgresql://metricasg_app:Pass@db:5432/metricasg_preprod_local?hostaddr=127.0.0.1", "metricasg_app", "metricasg_preprod_local"),
        ("postgresql://metricasg_app:Pass@db:5432/metricasg_preprod_local#frag", "metricasg_app", "metricasg_preprod_local"),
    ]
    for url, user, db in negatives:
        try:
            validate_database_url_structure(url, user, db)
        except ValueError:
            continue
        raise AssertionError(f"Expected failure for {url}")
    print("DATABASE_URL structural guard tests: 8/8 passed (1 positive, 7 negative)")


if __name__ == "__main__":
    run_tests()
