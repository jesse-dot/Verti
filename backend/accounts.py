"""User accounts: password hashing, bearer tokens, and user/profile persistence."""

from __future__ import annotations

import hashlib
import hmac
import re
import secrets
import uuid
from datetime import datetime, timedelta, timezone
from typing import Any

from fastapi import Depends, HTTPException, Request, status

from .db import Database, utc_now_iso

PBKDF2_ITERATIONS = 120_000
TOKEN_TTL_DAYS = 30
USERNAME_RE = re.compile(r"^[A-Za-z0-9_]{3,24}$")
MIN_PASSWORD_LENGTH = 8


def hash_password(password: str, *, iterations: int = PBKDF2_ITERATIONS) -> str:
    salt = secrets.token_bytes(16)
    digest = hashlib.pbkdf2_hmac("sha256", password.encode(), salt, iterations)
    return f"pbkdf2_sha256${iterations}${salt.hex()}${digest.hex()}"


def verify_password(password: str, stored: str) -> bool:
    try:
        algo, iters, salt_hex, digest_hex = stored.split("$")
        if algo != "pbkdf2_sha256":
            return False
        digest = hashlib.pbkdf2_hmac(
            "sha256", password.encode(), bytes.fromhex(salt_hex), int(iters)
        )
    except (ValueError, TypeError):
        return False
    return hmac.compare_digest(digest.hex(), digest_hex)


def _hash_token(token: str) -> str:
    return hashlib.sha256(token.encode()).hexdigest()


def validate_credentials(username: str, password: str) -> str | None:
    """Returns an error message, or None if valid."""
    if not USERNAME_RE.match(username):
        return "Username must be 3-24 characters: letters, numbers, underscore."
    if len(password) < MIN_PASSWORD_LENGTH:
        return f"Password must be at least {MIN_PASSWORD_LENGTH} characters."
    if len(password) > 256:
        return "Password is too long."
    return None


class DuplicateUsername(Exception):
    pass


def create_user(
    db: Database, *, username: str, password: str, display_name: str | None = None
) -> dict[str, Any]:
    user_id = f"usr_{uuid.uuid4().hex[:12]}"
    with db.connect() as conn:
        exists = conn.execute(
            "SELECT 1 FROM users WHERE username = ?", (username,)
        ).fetchone()
        if exists:
            raise DuplicateUsername(username)
        conn.execute(
            "INSERT INTO users (id, username, display_name, password_hash, created_at)"
            " VALUES (?, ?, ?, ?, ?)",
            (
                user_id,
                username,
                (display_name or username).strip() or username,
                hash_password(password),
                utc_now_iso(),
            ),
        )
    user = get_user(db, user_id)
    assert user is not None
    return user


def get_user(db: Database, user_id: str) -> dict[str, Any] | None:
    with db.connect() as conn:
        row = conn.execute("SELECT * FROM users WHERE id = ?", (user_id,)).fetchone()
    return dict(row) if row else None


def get_user_by_username(db: Database, username: str) -> dict[str, Any] | None:
    with db.connect() as conn:
        row = conn.execute(
            "SELECT * FROM users WHERE username = ?", (username,)
        ).fetchone()
    return dict(row) if row else None


def authenticate(db: Database, username: str, password: str) -> dict[str, Any] | None:
    user = get_user_by_username(db, username)
    if user is None:
        # Burn comparable time to blunt username enumeration.
        verify_password(password, hash_password("x" * 8, iterations=1000))
        return None
    return user if verify_password(password, user["password_hash"]) else None


def create_token(db: Database, user_id: str) -> str:
    token = secrets.token_urlsafe(32)
    now = datetime.now(timezone.utc)
    with db.connect() as conn:
        conn.execute(
            "INSERT INTO auth_tokens (token_hash, user_id, created_at, expires_at)"
            " VALUES (?, ?, ?, ?)",
            (
                _hash_token(token),
                user_id,
                now.isoformat(),
                (now + timedelta(days=TOKEN_TTL_DAYS)).isoformat(),
            ),
        )
    return token


def revoke_token(db: Database, token: str) -> None:
    with db.connect() as conn:
        conn.execute("DELETE FROM auth_tokens WHERE token_hash = ?", (_hash_token(token),))


def get_user_by_token(db: Database, token: str) -> dict[str, Any] | None:
    with db.connect() as conn:
        row = conn.execute(
            "SELECT u.*, t.expires_at AS _exp FROM auth_tokens t"
            " JOIN users u ON u.id = t.user_id WHERE t.token_hash = ?",
            (_hash_token(token),),
        ).fetchone()
    if row is None:
        return None
    data = dict(row)
    if datetime.fromisoformat(data.pop("_exp")) < datetime.now(timezone.utc):
        return None
    return data


def update_profile(
    db: Database, user_id: str, *, display_name: str | None, bio: str | None
) -> dict[str, Any]:
    with db.connect() as conn:
        if display_name is not None:
            conn.execute(
                "UPDATE users SET display_name = ? WHERE id = ?",
                (display_name.strip(), user_id),
            )
        if bio is not None:
            conn.execute("UPDATE users SET bio = ? WHERE id = ?", (bio.strip(), user_id))
    user = get_user(db, user_id)
    assert user is not None
    return user


def user_stats(db: Database, user_id: str) -> dict[str, int]:
    with db.connect() as conn:
        row = conn.execute(
            "SELECT COUNT(*) AS c, COALESCE(SUM(likes),0) AS l, COALESCE(SUM(saves),0) AS s"
            " FROM videos WHERE owner_id = ? AND status = 'ready'",
            (user_id,),
        ).fetchone()
    return {"videoCount": int(row["c"]), "totalLikes": int(row["l"]), "totalSaves": int(row["s"])}


def get_user_topics(db: Database, user_id: str) -> list[str]:
    with db.connect() as conn:
        rows = conn.execute(
            "SELECT topic_id FROM user_topics WHERE user_id = ? ORDER BY rowid ASC",
            (user_id,),
        ).fetchall()
    return [str(r["topic_id"]) for r in rows]


def set_user_topics(db: Database, user_id: str, topics: list[str]) -> list[str]:
    cleaned: list[str] = []
    seen: set[str] = set()
    for t in topics:
        val = t.strip().lower()
        if val and val not in seen:
            seen.add(val)
            cleaned.append(val)
    with db.connect() as conn:
        conn.execute("DELETE FROM user_topics WHERE user_id = ?", (user_id,))
        for topic_id in cleaned:
            conn.execute(
                "INSERT OR IGNORE INTO user_topics (user_id, topic_id) VALUES (?, ?)",
                (user_id, topic_id),
            )
    return cleaned


def follow_creator(db: Database, follower_id: str, creator_username: str) -> None:
    target = creator_username.strip()
    if not target:
        return
    with db.connect() as conn:
        conn.execute(
            "INSERT OR IGNORE INTO user_follows (follower_id, creator_username, created_at)"
            " VALUES (?, ?, ?)",
            (follower_id, target, utc_now_iso()),
        )


def unfollow_creator(db: Database, follower_id: str, creator_username: str) -> None:
    target = creator_username.strip()
    if not target:
        return
    with db.connect() as conn:
        conn.execute(
            "DELETE FROM user_follows WHERE follower_id = ? AND creator_username = ?",
            (follower_id, target),
        )


def list_following(db: Database, user_id: str) -> list[str]:
    with db.connect() as conn:
        rows = conn.execute(
            "SELECT creator_username FROM user_follows WHERE follower_id = ?"
            " ORDER BY created_at ASC, creator_username ASC",
            (user_id,),
        ).fetchall()
    return [str(r["creator_username"]) for r in rows]


def follower_count(db: Database, username: str) -> int:
    with db.connect() as conn:
        row = conn.execute(
            "SELECT COUNT(*) AS c FROM user_follows WHERE creator_username = ?",
            (username,),
        ).fetchone()
    return int(row["c"]) if row else 0


def complete_onboarding(
    db: Database,
    user_id: str,
    *,
    topics: list[str],
    follow_usernames: list[str],
) -> dict[str, Any]:
    set_user_topics(db, user_id, topics)
    me = get_user(db, user_id)
    my_username = me["username"].lower() if me else ""
    for name in follow_usernames:
        cleaned = name.strip()
        if cleaned and cleaned.lower() != my_username:
            follow_creator(db, user_id, cleaned)
    with db.connect() as conn:
        conn.execute(
            "UPDATE users SET onboarding_completed = 1 WHERE id = ?",
            (user_id,),
        )
    updated = get_user(db, user_id)
    assert updated is not None
    return updated


def _bearer(request: Request) -> str | None:
    header = request.headers.get("authorization", "")
    scheme, _, value = header.partition(" ")
    if scheme.lower() == "bearer" and value.strip():
        return value.strip()
    return None


def get_optional_user(request: Request) -> dict[str, Any] | None:
    token = _bearer(request)
    return get_user_by_token(request.app.state.db, token) if token else None


def get_current_user(request: Request) -> dict[str, Any]:
    user = get_optional_user(request)
    if user is None:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Authentication required",
            headers={"WWW-Authenticate": "Bearer"},
        )
    return user


CurrentUser = Depends(get_current_user)
OptionalUser = Depends(get_optional_user)


def request_token(request: Request) -> str | None:
    return _bearer(request)
