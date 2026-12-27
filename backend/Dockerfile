# Multi-arch (amd64 + arm64 / Raspberry Pi) FastAPI + SQLite + ffmpeg backend.
FROM python:3.12-slim

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    VERTI_DB_PATH=/data/verti.db \
    VERTI_MEDIA_DIR=/data/media \
    VERTI_UPLOADS_DIR=/data/uploads

RUN apt-get update \
    && apt-get install -y --no-install-recommends ffmpeg curl \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /app

COPY backend/requirements.txt ./backend/requirements.txt
RUN pip install --no-cache-dir -r backend/requirements.txt

COPY backend ./backend

RUN useradd --create-home --shell /bin/sh verti \
    && mkdir -p /data/media/clips /data/media/thumbs /data/uploads \
    && chown -R verti:verti /app /data

USER verti

EXPOSE 8000

HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 \
    CMD curl -fsS http://127.0.0.1:8000/health || exit 1

# Keep --workers 1 so SQLite writes and FastAPI BackgroundTasks stay serialized.
CMD ["uvicorn", "backend.app:app", "--host", "0.0.0.0", "--port", "8000", "--workers", "1", "--proxy-headers", "--forwarded-allow-ips=*"]
