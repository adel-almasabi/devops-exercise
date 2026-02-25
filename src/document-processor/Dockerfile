# Changes from original:
#   - Multi-stage build: compiler and headers are discarded from the final image
#   - Switched to python:3.11-alpine (smaller surface, fewer CVEs than slim-bookworm)
#   - psycopg2-binary → psycopg2 (binary wheels are glibc-linked; Alpine uses musl)
#   - Run as non-root uid 1000 to reduce attack surface
#   - Added HEALTHCHECK instruction so container runtimes can detect unhealthy state
#   - Added OCI/Docker LABELs for maintainability and security scanning
#
# Production note: for zero-CVE targets consider Chainguard's python image
#   (cgr.dev/chainguard/python) which ships only the Python runtime and nothing else.

FROM python:3.11-alpine AS builder

# Build-time deps for psycopg2; not carried into the final image
RUN apk add --no-cache gcc musl-dev libpq-dev

WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir --prefix=/install -r requirements.txt

# ── final stage ──────────────────────────────────────────────────────────────
FROM python:3.11-alpine

LABEL org.opencontainers.image.title="yellowpad-document-processor" \
      org.opencontainers.image.description="YellowPad Document Processor service" \
      org.opencontainers.image.source="https://github.com/yellowpad/devops-exercise" \
      org.opencontainers.image.vendor="YellowPad"

# Runtime-only PostgreSQL client library (psycopg2 links against libpq at runtime)
RUN apk add --no-cache libpq

WORKDIR /app
COPY --from=builder /install /usr/local
COPY app.py .

USER 1000

EXPOSE 8001

HEALTHCHECK --interval=15s --timeout=3s --start-period=20s --retries=3 \
  CMD python -c "import urllib.request; urllib.request.urlopen('http://localhost:8001/healthz')" || exit 1

CMD ["uvicorn", "app:app", "--host", "0.0.0.0", "--port", "8001"]
