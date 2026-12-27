"""SQLite schema and connection helpers for Verti videos and interaction events."""

from __future__ import annotations

import json
import sqlite3
from contextlib import contextmanager
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Iterator

SCHEMA_SQL = """
CREATE TABLE IF NOT EXISTS videos (
    id TEXT PRIMARY KEY,
    author TEXT NOT NULL,
    caption TEXT NOT NULL,
    topics_json TEXT NOT NULL DEFAULT '[]',
    playback_url TEXT NOT NULL,
    thumbnail_url TEXT,
    duration_ms INTEGER,
    content_score REAL NOT NULL DEFAULT 0.0,
    content_metrics_json TEXT NOT NULL DEFAULT '{}',
    likes INTEGER NOT NULL DEFAULT 0,
    saves INTEGER NOT NULL DEFAULT 0,
    completion_rate REAL NOT NULL DEFAULT 0.0,
    rewatch_ratio REAL NOT NULL DEFAULT 0.0,
    status TEXT NOT NULL DEFAULT 'ready',
    published_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS events (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    video_id TEXT NOT NULL,
    event_type TEXT NOT NULL,
    watch_time_ms INTEGER NOT NULL DEFAULT 0,
    created_at TEXT NOT NULL,
    FOREIGN KEY (video_id) REFERENCES videos(id) ON DELETE CASCADE
);

CREATE TABLE IF NOT EXISTS users (
    id TEXT PRIMARY KEY,
    username TEXT NOT NULL UNIQUE COLLATE NOCASE,
    display_name TEXT NOT NULL,
    password_hash TEXT NOT NULL,
    bio TEXT NOT NULL DEFAULT '',
    avatar_url TEXT,
    created_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS auth_tokens (
    token_hash TEXT PRIMARY KEY,
    user_id TEXT NOT NULL,
    created_at TEXT NOT NULL,
    expires_at TEXT NOT NULL,
    FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
);

CREATE TABLE IF NOT EXISTS user_badges (
    user_id TEXT NOT NULL,
    badge_id TEXT NOT NULL,
    awarded_at TEXT NOT NULL,
    PRIMARY KEY (user_id, badge_id),
    FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
);

CREATE TABLE IF NOT EXISTS user_topics (
    user_id TEXT NOT NULL,
    topic_id TEXT NOT NULL,
    PRIMARY KEY (user_id, topic_id),
    FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
);

CREATE TABLE IF NOT EXISTS user_follows (
    follower_id TEXT NOT NULL,
    creator_username TEXT NOT NULL COLLATE NOCASE,
    created_at TEXT NOT NULL,
    PRIMARY KEY (follower_id, creator_username),
    FOREIGN KEY (follower_id) REFERENCES users(id) ON DELETE CASCADE
);

CREATE INDEX IF NOT EXISTS idx_videos_published_at
    ON videos(published_at DESC, id ASC);

CREATE INDEX IF NOT EXISTS idx_events_video_id
    ON events(video_id, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_user_follows_creator
    ON user_follows(creator_username);
"""


def utc_now_iso() -> str:
    """Returns the current UTC timestamp formatted as ISO-8601 with trailing Z."""
    return datetime.now(timezone.utc).isoformat().replace("+00:00", "Z")


class Database:
    """Thin SQLite wrapper managing Verti videos and telemetry events."""

    def __init__(self, db_path: Path | str) -> None:
        self.db_path = Path(db_path)

    @contextmanager
    def connect(self) -> Iterator[sqlite3.Connection]:
        self.db_path.parent.mkdir(parents=True, exist_ok=True)
        conn = sqlite3.connect(str(self.db_path), check_same_thread=False)
        conn.row_factory = sqlite3.Row
        conn.execute("PRAGMA foreign_keys = ON;")
        try:
            yield conn
            conn.commit()
        except Exception:
            conn.rollback()
            raise
        finally:
            conn.close()

    def init_schema(self) -> None:
        with self.connect() as conn:
            conn.executescript(SCHEMA_SQL)
            # Migration: older databases lack videos.owner_id.
            cols = {r["name"] for r in conn.execute("PRAGMA table_info(videos)")}
            if "owner_id" not in cols:
                conn.execute("ALTER TABLE videos ADD COLUMN owner_id TEXT")
            conn.execute(
                "CREATE INDEX IF NOT EXISTS idx_videos_owner ON videos(owner_id)"
            )
            # Migration: older databases lack users.onboarding_completed.
            user_cols = {r["name"] for r in conn.execute("PRAGMA table_info(users)")}
            if "onboarding_completed" not in user_cols:
                conn.execute(
                    "ALTER TABLE users ADD COLUMN onboarding_completed INTEGER NOT NULL DEFAULT 0"
                )

    def insert_video(
        self,
        *,
        video_id: str,
        author: str,
        caption: str,
        topics: list[str] | None = None,
        playback_url: str = "",
        thumbnail_url: str | None = None,
        duration_ms: int | None = None,
        content_score: float = 0.0,
        content_metrics: dict[str, float] | None = None,
        likes: int = 0,
        saves: int = 0,
        completion_rate: float = 0.0,
        rewatch_ratio: float = 0.0,
        status: str = "ready",
        published_at: str | None = None,
        owner_id: str | None = None,
    ) -> dict[str, Any]:
        timestamp = published_at or utc_now_iso()
        topics_list = list(topics or [])
        metrics_map = {str(k): float(v) for k, v in (content_metrics or {}).items()}

        with self.connect() as conn:
            conn.execute(
                """
                INSERT INTO videos (
                    id, author, caption, topics_json, playback_url, thumbnail_url,
                    duration_ms, content_score, content_metrics_json, likes, saves,
                    completion_rate, rewatch_ratio, status, published_at
                )
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                (
                    video_id,
                    author,
                    caption,
                    json.dumps(topics_list),
                    playback_url,
                    thumbnail_url,
                    duration_ms,
                    float(content_score),
                    json.dumps(metrics_map),
                    int(likes),
                    int(saves),
                    float(completion_rate),
                    float(rewatch_ratio),
                    status,
                    timestamp,
                ),
            )
            if owner_id is not None:
                conn.execute(
                    "UPDATE videos SET owner_id = ? WHERE id = ?", (owner_id, video_id)
                )
        row = self.get_video_raw(video_id)
        assert row is not None
        return row

    def update_video_processed(
        self,
        video_id: str,
        *,
        playback_url: str,
        thumbnail_url: str | None,
        duration_ms: int | None,
        content_score: float,
        content_metrics: dict[str, float],
        status: str = "ready",
    ) -> dict[str, Any] | None:
        with self.connect() as conn:
            conn.execute(
                """
                UPDATE videos
                SET playback_url = ?,
                    thumbnail_url = ?,
                    duration_ms = ?,
                    content_score = ?,
                    content_metrics_json = ?,
                    status = ?
                WHERE id = ?
                """,
                (
                    playback_url,
                    thumbnail_url,
                    duration_ms,
                    float(content_score),
                    json.dumps({str(k): float(v) for k, v in content_metrics.items()}),
                    status,
                    video_id,
                ),
            )
        return self.get_video_raw(video_id)

    def mark_video_failed(self, video_id: str) -> None:
        with self.connect() as conn:
            conn.execute(
                "UPDATE videos SET status = 'failed' WHERE id = ?",
                (video_id,),
            )

    def get_video_raw(self, video_id: str) -> dict[str, Any] | None:
        with self.connect() as conn:
            row = conn.execute(
                "SELECT * FROM videos WHERE id = ?",
                (video_id,),
            ).fetchone()
        return dict(row) if row is not None else None

    def list_videos(
        self,
        *,
        topic: str | None = None,
        cursor: str | None = None,
        limit: int = 10,
        base_url: str | None = None,
        owner_id: str | None = None,
    ) -> tuple[list[dict[str, Any]], str | None]:
        offset = 0
        if cursor is not None and cursor != "":
            try:
                offset = int(cursor)
            except ValueError:
                return [], None
            if offset < 0:
                return [], None

        with self.connect() as conn:
            if owner_id is None:
                rows = conn.execute(
                    """
                    SELECT * FROM videos
                    WHERE status = 'ready'
                    ORDER BY published_at DESC, id ASC
                    """
                ).fetchall()
            else:
                rows = conn.execute(
                    """
                    SELECT * FROM videos
                    WHERE status = 'ready' AND owner_id = ?
                    ORDER BY published_at DESC, id ASC
                    """,
                    (owner_id,),
                ).fetchall()

        filtered: list[dict[str, Any]] = []
        topic_filter = topic.strip() if topic else None
        for row in rows:
            topics = _parse_topics(row["topics_json"])
            if topic_filter and topic_filter not in topics:
                continue
            filtered.append(row_to_video_item_json(row, base_url=base_url))

        if offset >= len(filtered):
            return [], None

        end = min(offset + limit, len(filtered))
        page_items = filtered[offset:end]
        next_cursor = str(end) if end < len(filtered) else None
        return page_items, next_cursor

    def record_event(
        self,
        *,
        video_id: str,
        event_type: str,
        watch_time_ms: int = 0,
        created_at: str | None = None,
    ) -> dict[str, Any]:
        timestamp = created_at or utc_now_iso()
        with self.connect() as conn:
            cur = conn.execute(
                """
                INSERT INTO events (video_id, event_type, watch_time_ms, created_at)
                VALUES (?, ?, ?, ?)
                """,
                (video_id, event_type, int(watch_time_ms), timestamp),
            )
            event_id = int(cur.lastrowid)

            if event_type == "liked":
                conn.execute(
                    "UPDATE videos SET likes = likes + 1 WHERE id = ?",
                    (video_id,),
                )
            elif event_type == "saved":
                conn.execute(
                    "UPDATE videos SET saves = saves + 1 WHERE id = ?",
                    (video_id,),
                )

        return {
            "id": event_id,
            "video_id": video_id,
            "event_type": event_type,
            "watch_time_ms": int(watch_time_ms),
            "created_at": timestamp,
        }

    def list_events(self, video_id: str | None = None) -> list[dict[str, Any]]:
        with self.connect() as conn:
            if video_id is not None:
                rows = conn.execute(
                    "SELECT * FROM events WHERE video_id = ? ORDER BY id ASC",
                    (video_id,),
                ).fetchall()
            else:
                rows = conn.execute("SELECT * FROM events ORDER BY id ASC").fetchall()
        return [dict(row) for row in rows]


def _parse_topics(raw: str | None) -> list[str]:
    if not raw:
        return []
    try:
        parsed = json.loads(raw)
        if isinstance(parsed, list):
            return [str(item) for item in parsed]
    except json.JSONDecodeError:
        pass
    return []


def _parse_metrics(raw: str | None) -> dict[str, float]:
    if not raw:
        return {}
    try:
        parsed = json.loads(raw)
        if isinstance(parsed, dict):
            return {
                str(key): float(value)
                for key, value in parsed.items()
                if isinstance(value, (int, float))
            }
    except json.JSONDecodeError:
        pass
    return {}


def _resolve_url(url: str | None, base_url: str | None) -> str | None:
    if url is None or url == "":
        return url
    if base_url and url.startswith("/"):
        return f"{base_url.rstrip('/')}{url}"
    return url


def row_to_video_item_json(
    row: sqlite3.Row | dict[str, Any],
    *,
    base_url: str | None = None,
) -> dict[str, Any]:
    """Serializes a database row into the exact JSON contract expected by `VideoItem.fromJson`."""
    playback_url = _resolve_url(row["playback_url"], base_url) or ""
    thumbnail_url = _resolve_url(row["thumbnail_url"], base_url)

    payload: dict[str, Any] = {
        "id": row["id"],
        "url": playback_url,
        "author": row["author"],
        "caption": row["caption"],
        "likes": int(row["likes"]),
        "completionRate": float(row["completion_rate"]),
        "rewatchRatio": float(row["rewatch_ratio"]),
        "saves": int(row["saves"]),
        "publishedAt": row["published_at"],
        "topics": _parse_topics(row["topics_json"]),
        "contentScore": float(row["content_score"]),
        "contentMetrics": _parse_metrics(row["content_metrics_json"]),
    }
    if thumbnail_url is not None:
        payload["thumbnailUrl"] = thumbnail_url
    if row["duration_ms"] is not None:
        payload["durationMs"] = int(row["duration_ms"])
    return payload
