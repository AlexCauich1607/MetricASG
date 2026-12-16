# syntax=docker/dockerfile:1
FROM python:3.11-trixie@sha256:540a82a61964e04df689de5f0a278cf15e192b5689df41a252f76b46786c6867 AS base

WORKDIR /code

COPY apt-packages.lock .
RUN apt-get update \
    && xargs -a apt-packages.lock apt-get install -y --no-install-recommends --no-upgrade \
    && rm -rf /var/lib/apt/lists/*

COPY requirements.txt .
RUN pip install --no-cache-dir --require-hashes -r requirements.txt

COPY alembic.ini .
COPY ./alembic ./alembic
COPY ./app ./app

FROM base AS test

COPY requirements-test.txt .
RUN pip install --no-cache-dir --require-hashes -r requirements.txt -r requirements-test.txt

COPY pytest.ini .
COPY ./tests ./tests

CMD ["python", "-m", "pytest", "-ra"]

FROM base AS runtime

CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8000"]
