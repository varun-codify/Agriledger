# AgriLedger — production image.
# Compiles the Reflex frontend at build time so the running server serves
# both the API and the SPA on one port. Runs as a non-root user.

FROM python:3.11-slim

ENV PYTHONUNBUFFERED=1 \
    PYTHONDONTWRITEBYTECODE=1 \
    NODE_MAJOR=20 \
    REFLEX_ENV=prod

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

# Compile the frontend bundle into .web/_static. The app imports cleanly
# without touching the database (lazy clients), so this works at build time.
# Ensure unzip is present (belt-and-suspenders; Render's layer cache has
# previously served a stale apt layer missing unzip).
RUN apt-get update \
    && apt-get install -y --no-install-recommends unzip \
    && rm -rf /var/lib/apt/lists/* \
    && which unzip

# A non-root user owns the tree so the running server never needs root.
RUN useradd --create-home --shell /bin/bash appuser \
    && reflex export --frontend-only --no-zip \
    && chown -R appuser:appuser /app

USER appuser
ENV HOME=/home/appuser

EXPOSE 8000

# Reflex /_health pings the DB and mounts nothing; safe for orchestration.
# Render and similar hosts inject PORT, so honour it here too.
HEALTHCHECK --interval=30s --timeout=5s --start-period=40s --retries=3 \
    CMD curl -fsS "http://localhost:${PORT:-8000}/_health" || exit 1

# Prod mode serves the compiled frontend + API + websockets on one port.
# $PORT is injected by container hosts (Render/Railway); fall back to 8000 locally.
CMD ["sh", "-c", "reflex run --env prod --backend-host 0.0.0.0 --backend-port ${PORT:-8000}"]
