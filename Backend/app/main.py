from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse
from sqlalchemy.exc import SQLAlchemyError
from app.database.readiness import schema_is_current
from alembic.script.revision import RevisionError
from alembic.util.exc import CommandError

from app.controllers import controllers
from app.core.config import settings
from app.database.database import SessionLocal

app = FastAPI(
    title="ASG Metrics API",
    version="1.0.0",
    description=(
        "Backend de ASG Metrics con FastAPI, PostgreSQL "
        "y controladores generados dinámicamente."
    )
)


origins = [
    origin.strip()
    for origin in settings.cors_origins.split(",")
    if origin.strip()
]


app.add_middleware(
    CORSMiddleware,
    allow_origins=origins,
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)


for controller in controllers:
    app.include_router(controller.router)


@app.get("/")
def root():
    return {
        "status": "running",
        "api": "ASG Metrics",
        "version": "1.0.0"
    }


@app.get("/health")
def health_live():
    return {"status": "ok"}


@app.get("/health/ready")
def health_ready():
    try:
        with SessionLocal() as db:
            if not schema_is_current(db.connection()):
                return JSONResponse(
                    status_code=503,
                    content={"status": "not_ready", "database": "ok", "schema": "not_current"},
                )
        return {"status": "ready", "database": "ok"}
    except SQLAlchemyError:
        return JSONResponse(
            status_code=503,
            content={"status": "not_ready", "database": "unavailable"},
        )
    except (CommandError, RevisionError, OSError, ImportError, SyntaxError):
        return JSONResponse(
            status_code=503,
            content={"status": "not_ready", "schema": "unavailable"},
        )
