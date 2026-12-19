import os
import sys
from psycopg2 import connect
from psycopg2.extras import RealDictCursor
from psycopg2 import sql


def main() -> None:
    admin_dsn = os.environ["ADMIN_DATABASE_URL"]
    app_user = os.environ["APP_DB_USER"]
    app_password = os.environ["APP_DB_PASSWORD"]
    db_name = os.environ["POSTGRES_DB"]

    with connect(admin_dsn) as conn:
        conn.autocommit = True
        with conn.cursor(cursor_factory=RealDictCursor) as cur:
            cur.execute("SELECT 1 FROM pg_roles WHERE rolname = %s", (app_user,))
            exists = cur.fetchone() is not None
            if not exists:
                cur.execute(
                    sql.SQL(
                        "CREATE ROLE {} WITH LOGIN PASSWORD %s "
                        "NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION"
                    ).format(sql.Identifier(app_user)),
                    (app_password,),
                )
            else:
                cur.execute(
                    sql.SQL(
                        "ALTER ROLE {} WITH LOGIN PASSWORD %s "
                        "NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION"
                    ).format(sql.Identifier(app_user)),
                    (app_password,),
                )

            cur.execute(
                sql.SQL("GRANT CONNECT ON DATABASE {} TO {}").format(
                    sql.Identifier(db_name),
                    sql.Identifier(app_user),
                )
            )
            cur.execute(
                sql.SQL("GRANT USAGE ON SCHEMA public TO {}").format(
                    sql.Identifier(app_user),
                )
            )
            cur.execute(
                sql.SQL("GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO {}").format(
                    sql.Identifier(app_user),
                )
            )
            cur.execute(
                sql.SQL("GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO {}").format(
                    sql.Identifier(app_user),
                )
            )
            cur.execute(
                sql.SQL(
                    "ALTER DEFAULT PRIVILEGES IN SCHEMA public "
                    "GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO {}"
                ).format(sql.Identifier(app_user))
            )
            cur.execute(
                sql.SQL(
                    "ALTER DEFAULT PRIVILEGES IN SCHEMA public "
                    "GRANT USAGE, SELECT ON SEQUENCES TO {}"
                ).format(sql.Identifier(app_user))
            )

            cur.execute(
                "SELECT rolname, rolsuper, rolinherit, rolcreaterole, rolcreatedb, rolcanlogin, rolbypassrls "
                "FROM pg_roles WHERE rolname = %s",
                (app_user,),
            )
            role_info = dict(cur.fetchone())
            if role_info["rolsuper"] or role_info["rolcreatedb"] or role_info["rolcreaterole"] or role_info["rolbypassrls"]:
                raise SystemExit(f"Unsafe privileges on app role: {role_info}")
            print("App DB role verified:", role_info)


if __name__ == "__main__":
    main()
