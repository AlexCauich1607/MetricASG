from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse
from sqlalchemy import text
from sqlalchemy.exc import SQLAlchemyError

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
    db = SessionLocal()
    try:
        db.execute(text("SELECT 1"))
        return {"status": "ready", "database": "ok"}
    except SQLAlchemyError:
        return JSONResponse(
            status_code=503,
            content={"status": "not_ready", "database": "unavailable"},
        )
    finally:
        db.close()