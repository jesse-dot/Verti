"""Badge catalog and idempotent award logic."""

from __future__ import annotations

from typing import Any

from .db import Database, utc_now_iso

BADGE_CATALOG: list[dict[str, str]] = [
    {"id": "welcome", "label": "Welcome", "description": "Created a Verti account.", "icon": "waving_hand"},
    {"id": "first_upload", "label": "First Upload", "description": "Published your first clip.", "icon": "upload"},
    {"id": "creator_10", "label": "Prolific Creator", "description": "Published 10 clips.", "icon": "movie"},
    {"id": "rodeo_rider", "label": "Rodeo Rider", "description": "Published a rodeo clip.", "icon": "sports_score"},
    {"id": "crowd_favorite", "label": "Crowd Favorite", "description": "Earned 10 likes across your clips.", "icon": "favorite"},
    {"id": "saved_gem", "label": "Saved Gem", "description": "Earned 5 saves across your clips.", "icon": "bookmark"},
]
_BY_ID = {b["id"]: b for b in BADGE_CATALOG}

LIKE_THRESHOLD = 10
SAVE_THRESHOLD = 5
PROLIFIC_THRESHOLD = 10


def award_badge(db: Database, user_id: str, badge_id: str) -> bool:
    """Awards a badge once. Returns True if newly awarded."""
    if badge_id not in _BY_ID:
        raise ValueError(f"Unknown badge: {badge_id}")
    with db.connect() as conn:
        cur = conn.execute(
            "INSERT OR IGNORE INTO user_badges (user_id, badge_id, awarded_at)"
            " VALUES (?, ?, ?)",
            (user_id, badge_id, utc_now_iso()),
        )
        return cur.rowcount > 0


def list_user_badges(db: Database, user_id: str) -> list[dict[str, Any]]:
    with db.connect() as conn:
        rows = conn.execute(
            "SELECT badge_id, awarded_at FROM user_badges WHERE user_id = ?"
            " ORDER BY awarded_at ASC, badge_id ASC",
            (user_id,),
        ).fetchall()
    return [
        {**_BY_ID[r["badge_id"]], "awardedAt": r["awarded_at"]}
        for r in rows
        if r["badge_id"] in _BY_ID
    ]


def evaluate_badges(db: Database, user_id: str) -> list[str]:
    """Awards every badge the user currently qualifies for; returns new badge ids."""
    import json

    with db.connect() as conn:
        rows = conn.execute(
            "SELECT likes, saves, topics_json FROM videos"
            " WHERE owner_id = ? AND status = 'ready'",
            (user_id,),
        ).fetchall()
    likes = sum(r["likes"] for r in rows)
    saves = sum(r["saves"] for r in rows)
    rodeo = any("rodeo" in json.loads(r["topics_json"] or "[]") for r in rows)
    earned = ["welcome"]
    if rows:
        earned.append("first_upload")
    if len(rows) >= PROLIFIC_THRESHOLD:
        earned.append("creator_10")
    if rodeo:
        earned.append("rodeo_rider")
    if likes >= LIKE_THRESHOLD:
        earned.append("crowd_favorite")
    if saves >= SAVE_THRESHOLD:
        earned.append("saved_gem")
    return [b for b in earned if award_badge(db, user_id, b)]
