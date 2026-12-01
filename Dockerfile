# AgriLedger — production image.
# Compiles the Reflex frontend at build time so the running server serves
# both the API and the SPA on one port. Runs as a non-root user.

FROM python:3.11-slim

# Cache bust: rebuild everything after this point
ARG CACHEBUST=1

ENV PYTHONUNBUFFERED=1 \
    PYTHONDONTWRITEBYTECODE=1 \
    NODE_MAJOR=20 \
    REFLEX_ENV=prod \
    NODE_OPTIONS=--max-old-space-size=256

WORKDIR /app

# Node.js is required to compile the Reflex frontend during the build.
RUN apt-get update \
    && apt-get install -y --no-install-recommends curl ca-certificates unzip \
    && curl -fsSL https://deb.nodesource.com/setup_${NODE_MAJOR}.x | bash - \
    && apt-get install -y --no-install-recommends nodejs \
    && rm -rf /var/lib/apt/lists/*

# Install Python dependencies first (better layer caching).
COPY requirements.txt ./
RUN pip install --no-cache-dir -r requirements.txt

# Copy the application source.
COPY . .

# A non-root user owns the tree so the running server never needs root.
RUN useradd --create-home --shell /bin/bash appuser \
    && reflex export --frontend-only --no-zip \
    && chown -R appuser:appuser /app

# Ensure the app can write to the .web directory and any runtime files
RUN mkdir -p /app/.web/_static && chown -R appuser:appuser /app/.web

USER appuser
ENV HOME=/home/appuser

EXPOSE 8000

# Reflex /_health pings the DB and mounts nothing; safe for orchestration.
# Render and similar hosts inject PORT, so honour it here too.
HEALTHCHECK --interval=30s --timeout=5s --start-period=60s --retries=3 \
    CMD curl -fsS "http://localhost:${PORT:-8000}/_health" || exit 1

# Prod mode serves the compiled frontend + API + websockets on one port.
# $PORT is injected by container hosts (Render/Railway); fall back to 8000 locally.
# Use 0.0.0.0 to bind to all interfaces so the host can reach the app.
CMD ["sh", "-c", "reflex run --env prod --backend-host 0.0.0.0 --backend-port ${PORT:-8000} --frontend-port ${PORT:-8000}"]