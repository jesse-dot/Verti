"""FastAPI application factory wiring CORS, static media serving, and feed routes."""

from __future__ import annotations

import os
from contextlib import asynccontextmanager
from pathlib import Path
from typing import AsyncIterator

from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware
from fastapi.staticfiles import StaticFiles

from .db import Database
from .media_pipeline import MediaPipeline, RodeoScorerFn, TranscodeFn
from .routes.feed import router as feed_router
from .routes.users import router as users_router

BACKEND_DIR = Path(__file__).resolve().parent
DEFAULT_DATA_DIR = BACKEND_DIR / "data"


def create_app(
    *,
    db_path: Path | str | None = None,
    media_dir: Path | str | None = None,
    uploads_dir: Path | str | None = None,
    transcode_fn: TranscodeFn | None = None,
    rodeo_scorer_fn: RodeoScorerFn | None = None,
    initialize_storage: bool = True,
) -> FastAPI:
    """Creates and configures a Verti FastAPI application instance."""
    resolved_db_path = Path(
        db_path or os.environ.get("VERTI_DB_PATH") or (DEFAULT_DATA_DIR / "verti.db")
    )
    resolved_media_dir = Path(
        media_dir or os.environ.get("VERTI_MEDIA_DIR") or (DEFAULT_DATA_DIR / "media")
    )
    resolved_uploads_dir = Path(
        uploads_dir
        or os.environ.get("VERTI_UPLOADS_DIR")
        or (DEFAULT_DATA_DIR / "uploads")
    )

    db = Database(resolved_db_path)

    def _ensure_storage() -> None:
        resolved_media_dir.mkdir(parents=True, exist_ok=True)
        (resolved_media_dir / "clips").mkdir(parents=True, exist_ok=True)
        (resolved_media_dir / "thumbs").mkdir(parents=True, exist_ok=True)
        resolved_uploads_dir.mkdir(parents=True, exist_ok=True)
        db.init_schema()

    if initialize_storage:
        _ensure_storage()

    pipeline = MediaPipeline(
        db=db,
        media_dir=resolved_media_dir,
        transcode_fn=transcode_fn,
        rodeo_scorer_fn=rodeo_scorer_fn,
    )

    @asynccontextmanager
    async def lifespan(_: FastAPI) -> AsyncIterator[None]:
        _ensure_storage()
        yield

    application = FastAPI(
        title="Verti Media & Feed API",
        version="0.1.0",
        lifespan=lifespan,
    )

    application.add_middleware(
        CORSMiddleware,
        allow_origins=["*"],
        allow_credentials=False,
        allow_methods=["*"],
        allow_headers=["*"],
    )

    application.state.db = db
    application.state.pipeline = pipeline
    application.state.media_dir = resolved_media_dir
    application.state.uploads_dir = resolved_uploads_dir

    application.mount(
        "/media",
        StaticFiles(directory=str(resolved_media_dir), check_dir=False),
        name="media",
    )

    @application.get("/health")
    def health() -> dict[str, str]:
        return {"status": "ok"}

    application.include_router(feed_router)
    application.include_router(users_router)
    return application


app = create_app(initialize_storage=False)
