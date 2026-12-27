"""Auth, profile, and badge routes."""

from __future__ import annotations

from typing import Any

from fastapi import APIRouter, HTTPException, Query, Request, status
from pydantic import BaseModel, Field

from .. import accounts
from ..accounts import CurrentUser, DuplicateUsername, OptionalUser
from ..badges import BADGE_CATALOG, evaluate_badges, list_user_badges
from ..db import Database
from ..recommendations import recommend_creators

router = APIRouter()


class Credentials(BaseModel):
    username: str = Field(..., max_length=64)
    password: str = Field(..., max_length=256)
    display_name: str | None = Field(default=None, max_length=50)


class ProfileUpdate(BaseModel):
    display_name: str | None = Field(default=None, min_length=1, max_length=50)
    bio: str | None = Field(default=None, max_length=300)


class OnboardingRequest(BaseModel):
    topics: list[str] = Field(default_factory=list, max_length=20)
    follow_usernames: list[str] = Field(default_factory=list, max_length=50)


def profile_json(db: Database, user: dict[str, Any]) -> dict[str, Any]:
    following = accounts.list_following(db, user["id"])
    return {
        "id": user["id"],
        "username": user["username"],
        "displayName": user["display_name"],
        "bio": user["bio"],
        "avatarUrl": user["avatar_url"],
        "createdAt": user["created_at"],
        **accounts.user_stats(db, user["id"]),
        "badges": list_user_badges(db, user["id"]),
        "preferredTopics": accounts.get_user_topics(db, user["id"]),
        "following": following,
        "followingCount": len(following),
        "followerCount": accounts.follower_count(db, user["username"]),
        "onboardingCompleted": bool(user.get("onboarding_completed", 0)),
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


@router.put("/users/me/onboarding")
def complete_onboarding(
    request: Request, body: OnboardingRequest, user: dict[str, Any] = CurrentUser
) -> dict[str, Any]:
    db: Database = request.app.state.db
    updated = accounts.complete_onboarding(
        db,
        user["id"],
        topics=body.topics,
        follow_usernames=body.follow_usernames,
    )
    return profile_json(db, updated)


@router.post("/users/{username}/follow")
def follow_user(
    request: Request, username: str, user: dict[str, Any] = CurrentUser
) -> dict[str, Any]:
    target = username.strip()
    if not target:
        raise HTTPException(status_code=422, detail="Username is required")
    if target.lower() == user["username"].lower():
        raise HTTPException(status_code=400, detail="Cannot follow yourself")
    db: Database = request.app.state.db
    accounts.follow_creator(db, user["id"], target)
    return {"following": True, "username": target}


@router.delete("/users/{username}/follow")
def unfollow_user(
    request: Request, username: str, user: dict[str, Any] = CurrentUser
) -> dict[str, Any]:
    target = username.strip()
    db: Database = request.app.state.db
    accounts.unfollow_creator(db, user["id"], target)
    return {"following": False, "username": target}


@router.get("/creators/recommended")
def recommended_creators(
    request: Request,
    topics: str = Query(default=""),
    limit: int = Query(default=3, ge=1, le=20),
    user: dict[str, Any] | None = OptionalUser,
) -> dict[str, Any]:
    db: Database = request.app.state.db
    topic_list = [t.strip() for t in topics.split(",") if t.strip()]
    following = set(accounts.list_following(db, user["id"])) if user else set()
    creators = recommend_creators(
        db,
        topics=topic_list,
        limit=limit,
        exclude_username=user["username"] if user else None,
        following=following,
    )
    return {"creators": creators}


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
