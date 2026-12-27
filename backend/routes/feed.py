"""Feed, upload, and interaction telemetry API routes."""

from __future__ import annotations

import json
import uuid
from pathlib import Path
from typing import Any, Literal

from fastapi import (
    APIRouter,
    BackgroundTasks,
    File,
    Form,
    HTTPException,
    Query,
    Request,
    UploadFile,
    status,
)
from pydantic import BaseModel, Field

from ..accounts import CurrentUser
from ..badges import evaluate_badges
from ..db import Database
from ..media_pipeline import MediaPipeline

router = APIRouter()

MAX_UPLOAD_BYTES = 200 * 1024 * 1024

EventType = Literal["watch_time_ms", "completed", "rewatched", "liked", "saved"]


class EventCreateRequest(BaseModel):
    video_id: str = Field(..., min_length=1)
    event_type: EventType
    watch_time_ms: int = Field(default=0, ge=0)


def _parse_topics_field(raw: str) -> list[str]:
    stripped = raw.strip()
    if not stripped:
        return []
    if stripped.startswith("["):
        try:
            decoded = json.loads(stripped)
            if isinstance(decoded, list):
                return [str(item).strip() for item in decoded if str(item).strip()]
        except json.JSONDecodeError:
            pass
    return [part.strip() for part in stripped.split(",") if part.strip()]


@router.get("/feed")
def get_feed(
    request: Request,
    topic: str | None = Query(default=None),
    cursor: str | None = Query(default=None),
    limit: int = Query(default=10, ge=1, le=50),
) -> dict[str, Any]:
    """Returns cursor-paginated video items formatted for `VideoItem.fromJson`."""
    db: Database = request.app.state.db
    items, next_cursor = db.list_videos(
        topic=topic,
        cursor=cursor,
        limit=limit,
        base_url=str(request.base_url),
    )
    return {
        "items": items,
        "next_cursor": next_cursor,
    }


@router.post("/videos/upload", status_code=status.HTTP_202_ACCEPTED)
async def upload_video(
    request: Request,
    background_tasks: BackgroundTasks,
    file: UploadFile = File(...),
    caption: str = Form(...),
    topics: str = Form(default=""),
    user: dict[str, Any] = CurrentUser,
) -> dict[str, Any]:
    """Accepts a multipart video upload + metadata and queues background transcoding."""
    db: Database = request.app.state.db
    pipeline: MediaPipeline = request.app.state.pipeline
    uploads_dir: Path = request.app.state.uploads_dir
    uploads_dir.mkdir(parents=True, exist_ok=True)

    video_id = f"vid_{uuid.uuid4().hex[:12]}"
    parsed_topics = _parse_topics_field(topics)

    suffix = Path(file.filename or "upload.mp4").suffix or ".mp4"
    raw_upload_path = uploads_dir / f"{video_id}{suffix}"

    ctype = (file.content_type or "").lower()
    if ctype and not (ctype.startswith("video/") or ctype == "application/octet-stream"):
        raise HTTPException(status_code=415, detail="Only video uploads are accepted")
    if not caption.strip():
        raise HTTPException(status_code=422, detail="Caption is required")
    contents = await file.read()
    if not contents:
        raise HTTPException(status_code=400, detail="Uploaded file is empty")
    if len(contents) > MAX_UPLOAD_BYTES:
        raise HTTPException(status_code=413, detail="Upload too large")
    raw_upload_path.write_bytes(contents)

    db.insert_video(
        video_id=video_id,
        author=user["username"],
        owner_id=user["id"],
        caption=caption.strip(),
        topics=parsed_topics,
        playback_url="",
        status="processing",
    )

    async def _process_and_award() -> None:
        await pipeline.process_video(
            video_id=video_id,
            raw_upload_path=raw_upload_path,
            topics=parsed_topics,
        )
        evaluate_badges(db, user["id"])

    background_tasks.add_task(_process_and_award)

    return {
        "job_id": video_id,
        "video_id": video_id,
        "status": "queued",
        "topics": parsed_topics,
    }


@router.post("/events", status_code=status.HTTP_201_CREATED)
def record_event(
    request: Request,
    payload: EventCreateRequest,
) -> dict[str, Any]:
    """Records a user interaction telemetry event for a video."""
    db: Database = request.app.state.db
    video = db.get_video_raw(payload.video_id)
    if video is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail=f"Video '{payload.video_id}' not found",
        )

    result = db.record_event(
        video_id=payload.video_id,
        event_type=payload.event_type,
        watch_time_ms=payload.watch_time_ms,
    )
    if video.get("owner_id") and payload.event_type in ("liked", "saved"):
        evaluate_badges(db, video["owner_id"])
    return result


@router.get("/videos/{video_id}")
def get_video_status(request: Request, video_id: str) -> dict[str, Any]:
    """Returns processing status for an uploaded video (processing/ready/failed)."""
    video = request.app.state.db.get_video_raw(video_id)
    if video is None:
        raise HTTPException(status_code=404, detail="Video not found")
    return {"video_id": video_id, "status": video["status"]}
