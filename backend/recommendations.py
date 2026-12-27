"""Topic-based creator recommendation logic (DB creators + curated fallback catalog)."""

from __future__ import annotations

import json
from typing import Any

from .db import Database

VALID_TOPICS: tuple[str, ...] = (
    "rodeo",
    "fursuits",
    "tech_tinkering",
    "gaming",
    "vr",
)

# Curated fallback creators (at least 3 per topic) so brand-new deployments
# always return 3 relevant creator suggestions for any topic selection.
CURATED_CREATORS: list[dict[str, Any]] = [
    {
        "username": "bull_arena_live",
        "displayName": "Bull Arena Live",
        "bio": "High-torque mechanical bull spinouts and arena highlights.",
        "topics": ["rodeo"],
        "followerCount": 1240,
        "videoCount": 18,
    },
    {
        "username": "arena_chutes",
        "displayName": "Arena Chutes",
        "bio": "Slow-mo chute releases and bucking breakdowns.",
        "topics": ["rodeo"],
        "followerCount": 860,
        "videoCount": 12,
    },
    {
        "username": "bucking_chute_tv",
        "displayName": "Bucking Chute TV",
        "bio": "Weekend rodeo circuits, rider form, and bull-riding clinics.",
        "topics": ["rodeo"],
        "followerCount": 690,
        "videoCount": 9,
    },
    {
        "username": "neon_paws",
        "displayName": "Neon Paws",
        "bio": "LED fursuit visors, dance comps, and con vlogs.",
        "topics": ["fursuits", "tech_tinkering"],
        "followerCount": 1480,
        "videoCount": 21,
    },
    {
        "username": "fluff_workshop",
        "displayName": "Fluff Workshop",
        "bio": "Foam carving, airbrush shading, and suit-making tips.",
        "topics": ["fursuits"],
        "followerCount": 940,
        "videoCount": 15,
    },
    {
        "username": "pawcraft_studio",
        "displayName": "Pawcraft Studio",
        "bio": "Custom tail mechanics, sewing tutorials, and fursuit reveals.",
        "topics": ["fursuits"],
        "followerCount": 710,
        "videoCount": 11,
    },
    {
        "username": "solder_bench",
        "displayName": "Solder Bench",
        "bio": "ESP32 teardowns, custom PCBs, and haptic wearables.",
        "topics": ["tech_tinkering", "vr"],
        "followerCount": 2150,
        "videoCount": 27,
    },
    {
        "username": "pcb_lab_daily",
        "displayName": "PCB Lab Daily",
        "bio": "Tiny microcontroller builds, 3D-printed enclosures, and bench hacks.",
        "topics": ["tech_tinkering"],
        "followerCount": 1120,
        "videoCount": 19,
    },
    {
        "username": "frame_perfect",
        "displayName": "Frame Perfect",
        "bio": "Boss parries, speedrun strats, and clutch clips.",
        "topics": ["gaming"],
        "followerCount": 2680,
        "videoCount": 34,
    },
    {
        "username": "sim_rig_vr",
        "displayName": "Sim Rig VR",
        "bio": "Force-feedback rally rigs in VR with telemetry overlays.",
        "topics": ["gaming", "vr"],
        "followerCount": 1590,
        "videoCount": 16,
    },
    {
        "username": "clutch_frames",
        "displayName": "Clutch Frames",
        "bio": "Competitive highlights, frame-data breakdowns, and retro challenges.",
        "topics": ["gaming"],
        "followerCount": 980,
        "videoCount": 14,
    },
    {
        "username": "spatial_dev",
        "displayName": "Spatial Dev",
        "bio": "OpenXR hand tracking, passthrough shaders, and standalone VR demos.",
        "topics": ["vr", "tech_tinkering"],
        "followerCount": 2340,
        "videoCount": 22,
    },
    {
        "username": "openxr_forge",
        "displayName": "OpenXR Forge",
        "bio": "Mixed-reality prototypes and VR locomotion experiments.",
        "topics": ["vr"],
        "followerCount": 890,
        "videoCount": 10,
    },
]


def recommend_creators(
    db: Database,
    *,
    topics: list[str],
    limit: int = 3,
    exclude_username: str | None = None,
    following: set[str] | None = None,
) -> list[dict[str, Any]]:
    """Returns up to `limit` creators best matching `topics`.

    Combines real video authors from the database with curated fallback
    creators so even a fresh instance recommends `limit` creators.
    """
    requested = [t.strip().lower() for t in topics if t.strip()]
    requested_set = set(requested)
    exclude_key = exclude_username.lower() if exclude_username else None
    following_lower = {u.lower() for u in (following or set())}

    candidates: dict[str, dict[str, Any]] = {}

    # 1. Seed with curated catalog.
    for entry in CURATED_CREATORS:
        key = entry["username"].lower()
        if key == exclude_key:
            continue
        candidates[key] = {
            "username": entry["username"],
            "displayName": entry["displayName"],
            "bio": entry["bio"],
            "topics": list(entry["topics"]),
            "followerCount": int(entry["followerCount"]),
            "videoCount": int(entry["videoCount"]),
            "_likes": int(entry["followerCount"]),
            "_from_db": False,
        }

    # 2. Enrich / add creators from real videos and user accounts in SQLite.
    with db.connect() as conn:
        video_rows = conn.execute(
            """
            SELECT author, topics_json, likes
            FROM videos
            WHERE status = 'ready'
            """
        ).fetchall()
        user_rows = conn.execute(
            "SELECT username, display_name, bio FROM users"
        ).fetchall()
        follow_counts = {
            row["creator_username"].lower(): int(row["c"])
            for row in conn.execute(
                "SELECT creator_username, COUNT(*) AS c FROM user_follows GROUP BY LOWER(creator_username)"
            ).fetchall()
        }

    users_by_lower = {r["username"].lower(): dict(r) for r in user_rows}

    db_authors: dict[str, dict[str, Any]] = {}
    for row in video_rows:
        author = str(row["author"]).strip()
        if not author:
            continue
        key = author.lower()
        if key == exclude_key:
            continue
        bucket = db_authors.setdefault(
            key,
            {"username": author, "topics": set(), "likes": 0, "videos": 0},
        )
        try:
            parsed = json.loads(row["topics_json"] or "[]")
            if isinstance(parsed, list):
                for topic in parsed:
                    t = str(topic).strip().lower()
                    if t:
                        bucket["topics"].add(t)
        except json.JSONDecodeError:
            pass
        bucket["likes"] += int(row["likes"] or 0)
        bucket["videos"] += 1

    for key, info in db_authors.items():
        user_row = users_by_lower.get(key)
        existing = candidates.get(key)
        merged_topics = sorted(
            set(existing["topics"] if existing else []) | set(info["topics"])
        )
        display_name = (
            user_row["display_name"]
            if user_row
            else (existing["displayName"] if existing else info["username"])
        )
        bio = (
            user_row["bio"]
            if user_row and user_row["bio"]
            else (existing["bio"] if existing else "Creator on Verti.")
        )
        base_followers = existing["followerCount"] if existing else 0
        candidates[key] = {
            "username": user_row["username"] if user_row else info["username"],
            "displayName": display_name,
            "bio": bio,
            "topics": merged_topics,
            "followerCount": max(base_followers, follow_counts.get(key, 0)),
            "videoCount": info["videos"],
            "_likes": info["likes"],
            "_from_db": True,
        }

    # Include real follower counts on remaining curated creators.
    for key, cand in candidates.items():
        if key in follow_counts and not cand["_from_db"]:
            cand["followerCount"] += follow_counts[key]

    def _sort_key(cand: dict[str, Any]) -> tuple[int, int, int, str]:
        cand_topics = {t.lower() for t in cand["topics"]}
        overlap = len(cand_topics & requested_set) if requested_set else 0
        # Prefer real DB creators with matching topics, then higher topic overlap,
        # then higher likes/followers, then deterministic username order.
        has_match = 1 if overlap > 0 else 0
        db_boost = 1 if (cand["_from_db"] and (has_match or not requested_set)) else 0
        return (
            -has_match,
            -overlap,
            -db_boost,
            -(cand["_likes"] + cand["followerCount"]),
            cand["username"].lower(),
        )

    ranked = sorted(candidates.values(), key=_sort_key)[: max(1, limit)]

    return [
        {
            "username": c["username"],
            "displayName": c["displayName"],
            "bio": c["bio"],
            "topics": c["topics"],
            "followerCount": c["followerCount"],
            "videoCount": c["videoCount"],
            "isFollowing": c["username"].lower() in following_lower,
        }
        for c in ranked
    ]
