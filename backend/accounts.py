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


def _bearer(request: Request) -> str | None:
    header = request.headers.get("authorization", "")
    scheme, _, value = header.partition(" ")
    if scheme.lower() == "bearer" and value.strip():
        return value.strip()
    return None


def get_current_user(request: Request) -> dict[str, Any]:
    token = _bearer(request)
    user = get_user_by_token(request.app.state.db, token) if token else None
    if user is None:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Authentication required",
            headers={"WWW-Authenticate": "Bearer"},
        )
    return user


CurrentUser = Depends(get_current_user)


def request_token(request: Request) -> str | None:
    return _bearer(request)
