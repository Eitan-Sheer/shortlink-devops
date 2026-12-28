# syntax=docker/dockerfile:1

# ---------- stage 1: build the virtual environment ----------
FROM ghcr.io/astral-sh/uv:python3.13-trixie-slim AS builder

WORKDIR /app
ENV UV_COMPILE_BYTECODE=1 \
    UV_LINK_MODE=copy \
    UV_PYTHON_DOWNLOADS=0

# Dependencies first - this layer is cached as long as the lockfile does not change
COPY pyproject.toml uv.lock ./
RUN --mount=type=cache,target=/root/.cache/uv \
    uv sync --frozen --no-install-project --no-dev

# Application code last - changes here do not invalidate the dependency layer
COPY app ./app

# ---------- stage 2: minimal runtime image ----------
FROM python:3.13-slim-trixie AS runtime

# Fixed Debian packages; pip, setuptools and wheel are not needed at runtime (Trivy findings)
RUN apt-get update && apt-get upgrade -y --no-install-recommends \
    && rm -rf /var/lib/apt/lists/* \
    && pip uninstall -y pip setuptools wheel

RUN groupadd --system --gid 10001 app \
    && useradd --system --uid 10001 --gid app --home-dir /app --shell /usr/sbin/nologin app

WORKDIR /app
# WORKDIR creates /app as root; the app user must own it to create shortlink.db without DATABASE_URL
RUN chown app:app /app
COPY --from=builder --chown=app:app /app /app

# Declared after the RUN lines, so a new version does not invalidate their cache
ARG APP_VERSION=dev
ENV PATH="/app/.venv/bin:$PATH" \
    PYTHONUNBUFFERED=1 \
    PYTHONDONTWRITEBYTECODE=1 \
    APP_VERSION=${APP_VERSION}

USER app
EXPOSE 8000

HEALTHCHECK --interval=30s --timeout=3s --start-period=10s --retries=3 \
    CMD python -c "import sys, urllib.request; sys.exit(0 if urllib.request.urlopen('http://127.0.0.1:8000/healthz', timeout=2).status == 200 else 1)"

CMD ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8000"]
