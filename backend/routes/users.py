"""Auth, profile, and badge routes."""

from __future__ import annotations

from typing import Any

from fastapi import APIRouter, HTTPException, Query, Request, status
from pydantic import BaseModel, Field

from .. import accounts
from ..accounts import CurrentUser, DuplicateUsername
from ..badges import BADGE_CATALOG, evaluate_badges, list_user_badges
from ..db import Database

router = APIRouter()


class Credentials(BaseModel):
    username: str = Field(..., max_length=64)
    password: str = Field(..., max_length=256)
    display_name: str | None = Field(default=None, max_length=50)


class ProfileUpdate(BaseModel):
    display_name: str | None = Field(default=None, min_length=1, max_length=50)
    bio: str | None = Field(default=None, max_length=300)


def profile_json(db: Database, user: dict[str, Any]) -> dict[str, Any]:
    return {
        "id": user["id"],
        "username": user["username"],
        "displayName": user["display_name"],
        "bio": user["bio"],
        "avatarUrl": user["avatar_url"],
        "createdAt": user["created_at"],
        **accounts.user_stats(db, user["id"]),
        "badges": list_user_badges(db, user["id"]),
    }


@router.post("/auth/register", status_code=status.HTTP_201_CREATED)
def register(request: Request, body: Credentials) -> dict[str, Any]:
    db: Database = request.app.state.db
    username = body.username.strip()
    error = accounts.validate_credentials(username, body.password)
    if error:
        raise HTTPException(status_code=422, detail=error)
    try:
        user = accounts.create_user(
            db, username=username, password=body.password, display_name=body.display_name
        )
    except DuplicateUsername:
        raise HTTPException(status_code=409, detail="Username already taken")
    evaluate_badges(db, user["id"])
    return {"token": accounts.create_token(db, user["id"]), "user": profile_json(db, user)}


@router.post("/auth/login")
def login(request: Request, body: Credentials) -> dict[str, Any]:
    db: Database = request.app.state.db
    user = accounts.authenticate(db, body.username.strip(), body.password)
    if user is None:
        raise HTTPException(status_code=401, detail="Invalid username or password")
    return {"token": accounts.create_token(db, user["id"]), "user": profile_json(db, user)}


@router.post("/auth/logout", status_code=status.HTTP_204_NO_CONTENT)
def logout(request: Request, user: dict[str, Any] = CurrentUser) -> None:
    token = accounts.request_token(request)
    if token:
        accounts.revoke_token(request.app.state.db, token)


@router.get("/users/me")
def me(request: Request, user: dict[str, Any] = CurrentUser) -> dict[str, Any]:
    return profile_json(request.app.state.db, user)


@router.patch("/users/me")
def update_me(
    request: Request, body: ProfileUpdate, user: dict[str, Any] = CurrentUser
) -> dict[str, Any]:
    db: Database = request.app.state.db
    updated = accounts.update_profile(
        db, user["id"], display_name=body.display_name, bio=body.bio
    )
    return profile_json(db, updated)


@router.get("/users/{username}")
def get_profile(request: Request, username: str) -> dict[str, Any]:
    db: Database = request.app.state.db
    user = accounts.get_user_by_username(db, username)
    if user is None:
        raise HTTPException(status_code=404, detail="User not found")
    return profile_json(db, user)


@router.get("/users/{username}/videos")
def get_user_videos(
    request: Request,
    username: str,
    cursor: str | None = Query(default=None),
    limit: int = Query(default=10, ge=1, le=50),
) -> dict[str, Any]:
    db: Database = request.app.state.db
    user = accounts.get_user_by_username(db, username)
    if user is None:
        raise HTTPException(status_code=404, detail="User not found")
    items, next_cursor = db.list_videos(
        cursor=cursor,
        limit=limit,
        base_url=str(request.base_url),
        owner_id=user["id"],
    )
    return {"items": items, "next_cursor": next_cursor}


@router.get("/badges")
def badge_catalog() -> dict[str, Any]:
    return {"badges": BADGE_CATALOG}
