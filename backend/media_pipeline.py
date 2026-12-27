"""Async media ingestion pipeline: 9:16 H.264/AAC transcode, poster extraction, and rodeo scoring."""

from __future__ import annotations

import asyncio
import importlib.util
import json
import logging
import math
import subprocess
from dataclasses import dataclass, field
from pathlib import Path
from typing import Callable

from .db import Database

logger = logging.getLogger(__name__)

REPO_ROOT = Path(__file__).resolve().parent.parent
DEFAULT_SCORE_RIDE_SCRIPT = REPO_ROOT / "tools" / "score_ride.py"


@dataclass(frozen=True)
class TranscodeResult:
    """Outputs produced by transcoding an uploaded clip and extracting its poster."""

    output_video_path: Path
    thumbnail_path: Path
    duration_ms: int | None = None


@dataclass(frozen=True)
class RideScoreResult:
    """Content-derived motion/intensity score and metrics for a clip."""

    content_score: float = 0.0
    content_metrics: dict[str, float] = field(default_factory=dict)


TranscodeFn = Callable[[Path, Path, Path], TranscodeResult]
RodeoScorerFn = Callable[[Path], RideScoreResult]


def _clamp_score(value: float) -> float:
    if not isinstance(value, (int, float)) or math.isnan(value) or math.isinf(value):
        return 0.0
    return max(0.0, min(1.0, float(value)))


def _probe_duration_ms(video_path: Path) -> int | None:
    try:
        proc = subprocess.run(
            [
                "ffprobe",
                "-v",
                "error",
                "-show_entries",
                "format=duration",
                "-of",
                "default=noprint_wrappers=1:nokey=1",
                str(video_path),
            ],
            capture_output=True,
            text=True,
            check=True,
        )
        seconds = float(proc.stdout.strip())
        if math.isfinite(seconds) and seconds > 0:
            return int(round(seconds * 1000))
    except (OSError, subprocess.SubprocessError, ValueError):
        return None
    return None


def run_ffmpeg_transcode(
    input_path: Path,
    output_video_path: Path,
    thumbnail_path: Path,
) -> TranscodeResult:
    """Transcodes input video to 9:16 H.264/AAC MP4 (faststart) and extracts a JPEG poster."""
    output_video_path.parent.mkdir(parents=True, exist_ok=True)
    thumbnail_path.parent.mkdir(parents=True, exist_ok=True)

    transcode_cmd = [
        "ffmpeg",
        "-y",
        "-i",
        str(input_path),
        "-vf",
        "scale=1080:1920:force_original_aspect_ratio=increase,crop=1080:1920,setsar=1",
        "-c:v",
        "libx264",
        "-preset",
        "veryfast",
        "-crf",
        "23",
        "-pix_fmt",
        "yuv420p",
        "-c:a",
        "aac",
        "-b:a",
        "128k",
        "-movflags",
        "+faststart",
        str(output_video_path),
    ]
    subprocess.run(transcode_cmd, check=True, capture_output=True)

    poster_cmd = [
        "ffmpeg",
        "-y",
        "-ss",
        "00:00:00.5",
        "-i",
        str(output_video_path),
        "-vframes",
        "1",
        "-q:v",
        "2",
        str(thumbnail_path),
    ]
    subprocess.run(poster_cmd, check=True, capture_output=True)

    duration_ms = _probe_duration_ms(output_video_path)
    return TranscodeResult(
        output_video_path=output_video_path,
        thumbnail_path=thumbnail_path,
        duration_ms=duration_ms,
    )


def score_rodeo_video(
    video_path: Path,
    *,
    script_path: Path = DEFAULT_SCORE_RIDE_SCRIPT,
) -> RideScoreResult:
    """Invokes `tools/score_ride.py` to score rodeo intensity, with safe fallback if unavailable."""
    if not script_path.exists():
        logger.info("score_ride.py not found at %s; using fallback score", script_path)
        return RideScoreResult(content_score=0.0, content_metrics={})

    # Prefer direct import if the module exposes `score_ride` or `score_video`.
    try:
        spec = importlib.util.spec_from_file_location("verti_score_ride", str(script_path))
        if spec is not None and spec.loader is not None:
            module = importlib.util.module_from_spec(spec)
            spec.loader.exec_module(module)
            scorer = getattr(module, "score_ride", None) or getattr(module, "score_video", None)
            if callable(scorer):
                raw_result = scorer(str(video_path))
                return _normalize_score_payload(raw_result)
    except ImportError as exc:
        logger.warning("Optional scoring dependency unavailable (%s); falling back to 0.0", exc)
        return RideScoreResult(content_score=0.0, content_metrics={})
    except Exception as exc:
        logger.warning("Direct import of score_ride.py failed (%s); attempting CLI fallback", exc)

    # CLI fallback expecting JSON output on stdout.
    try:
        proc = subprocess.run(
            ["python3", str(script_path), str(video_path)],
            capture_output=True,
            text=True,
            check=True,
        )
        parsed = json.loads(proc.stdout.strip())
        return _normalize_score_payload(parsed)
    except Exception as exc:
        logger.warning("CLI invocation of score_ride.py failed (%s); falling back to 0.0", exc)
        return RideScoreResult(content_score=0.0, content_metrics={})


def _normalize_score_payload(payload: object) -> RideScoreResult:
    if isinstance(payload, RideScoreResult):
        return RideScoreResult(
            content_score=_clamp_score(payload.content_score),
            content_metrics={
                str(k): float(v)
                for k, v in payload.content_metrics.items()
                if isinstance(v, (int, float)) and math.isfinite(float(v))
            },
        )
    if isinstance(payload, dict):
        raw_score = payload.get("content_score", payload.get("contentScore", payload.get("score", 0.0)))
        raw_metrics = payload.get("content_metrics", payload.get("contentMetrics", payload.get("metrics", {})))
        metrics: dict[str, float] = {}
        if isinstance(raw_metrics, dict):
            for key, value in raw_metrics.items():
                if isinstance(value, (int, float)) and math.isfinite(float(value)):
                    metrics[str(key)] = float(value)
        return RideScoreResult(
            content_score=_clamp_score(float(raw_score)) if isinstance(raw_score, (int, float)) else 0.0,
            content_metrics=metrics,
        )
    return RideScoreResult(content_score=0.0, content_metrics={})


class MediaPipeline:
    """Coordinates background video transcoding, thumbnail generation, and rodeo scoring."""

    def __init__(
        self,
        *,
        db: Database,
        media_dir: Path,
        media_url_prefix: str = "/media",
        transcode_fn: TranscodeFn | None = None,
        rodeo_scorer_fn: RodeoScorerFn | None = None,
    ) -> None:
        self.db = db
        self.media_dir = Path(media_dir)
        self.media_url_prefix = media_url_prefix.rstrip("/")
        self._transcode_fn: TranscodeFn = transcode_fn or run_ffmpeg_transcode
        self._rodeo_scorer_fn: RodeoScorerFn = rodeo_scorer_fn or score_rodeo_video

    async def process_video(
        self,
        *,
        video_id: str,
        raw_upload_path: Path,
        topics: list[str],
    ) -> dict[str, object] | None:
        """Transcodes the raw upload, scores rodeo clips, and marks the video ready in SQLite."""
        clips_dir = self.media_dir / "clips"
        thumbs_dir = self.media_dir / "thumbs"
        clips_dir.mkdir(parents=True, exist_ok=True)
        thumbs_dir.mkdir(parents=True, exist_ok=True)

        output_video = clips_dir / f"{video_id}.mp4"
        output_thumb = thumbs_dir / f"{video_id}.jpg"

        try:
            transcoded = await asyncio.to_thread(
                self._transcode_fn,
                raw_upload_path,
                output_video,
                output_thumb,
            )

            ride_score = RideScoreResult()
            normalized_topics = [topic.strip().lower() for topic in topics]
            if "rodeo" in normalized_topics:
                raw_score = await asyncio.to_thread(
                    self._rodeo_scorer_fn,
                    transcoded.output_video_path,
                )
                ride_score = _normalize_score_payload(raw_score)

            playback_url = f"{self.media_url_prefix}/clips/{transcoded.output_video_path.name}"
            thumbnail_url = f"{self.media_url_prefix}/thumbs/{transcoded.thumbnail_path.name}"

            return self.db.update_video_processed(
                video_id,
                playback_url=playback_url,
                thumbnail_url=thumbnail_url,
                duration_ms=transcoded.duration_ms,
                content_score=ride_score.content_score,
                content_metrics=ride_score.content_metrics,
                status="ready",
            )
        except Exception:
            logger.exception("Media processing failed for video %s", video_id)
            self.db.mark_video_failed(video_id)
            return None
        finally:
            try:
                if raw_upload_path.exists():
                    raw_upload_path.unlink()
            except OSError:
                pass
