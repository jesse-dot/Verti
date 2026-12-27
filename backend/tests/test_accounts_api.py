"""Tests for accounts, authenticated uploads, profiles, and badges."""

from __future__ import annotations

from pathlib import Path

from fastapi.testclient import TestClient

from backend.app import create_app
from backend.media_pipeline import RideScoreResult, TranscodeResult


def _transcode(input_path, output_video_path, thumbnail_path):
    output_video_path.parent.mkdir(parents=True, exist_ok=True)
    thumbnail_path.parent.mkdir(parents=True, exist_ok=True)
    output_video_path.write_bytes(b"mp4")
    thumbnail_path.write_bytes(b"jpg")
    return TranscodeResult(output_video_path, thumbnail_path, 9000)


def _score(_path):
    return RideScoreResult(content_score=0.5, content_metrics={"motionEnergy": 0.5})


def _app(tmp_path: Path):
    return create_app(
        db_path=tmp_path / "v.db",
        media_dir=tmp_path / "media",
        uploads_dir=tmp_path / "up",
        transcode_fn=_transcode,
        rodeo_scorer_fn=_score,
    )


def _register(client, name="alice", pw="password123"):
    r = client.post("/auth/register", json={"username": name, "password": pw})
    assert r.status_code == 201, r.text
    return r.json(), {"Authorization": f"Bearer {r.json()['token']}"}


def _upload(client, headers, topics="gaming", caption="clip"):
    return client.post(
        "/videos/upload",
        data={"caption": caption, "topics": topics},
        headers=headers,
        files={"file": ("a.mp4", b"bytes", "video/mp4")},
    )


def test_register_login_logout_flow(tmp_path: Path) -> None:
    with TestClient(_app(tmp_path)) as c:
        body, auth = _register(c)
        assert body["user"]["username"] == "alice"
        assert "password" not in str(body).lower().replace("password123", "")
        assert [b["id"] for b in body["user"]["badges"]] == ["welcome"]

        assert c.post("/auth/register", json={"username": "ALICE", "password": "password123"}).status_code == 409
        assert c.post("/auth/register", json={"username": "x", "password": "password123"}).status_code == 422
        assert c.post("/auth/register", json={"username": "bobby", "password": "short"}).status_code == 422

        assert c.post("/auth/login", json={"username": "alice", "password": "wrongpass1"}).status_code == 401
        assert c.post("/auth/login", json={"username": "nobody", "password": "password123"}).status_code == 401
        ok = c.post("/auth/login", json={"username": "Alice", "password": "password123"})
        assert ok.status_code == 200
        token_hdr = {"Authorization": f"Bearer {ok.json()['token']}"}

        assert c.get("/users/me", headers=token_hdr).json()["username"] == "alice"
        assert c.post("/auth/logout", headers=token_hdr).status_code == 204
        assert c.get("/users/me", headers=token_hdr).status_code == 401
        assert c.get("/users/me", headers=auth).status_code == 200  # other session lives
        assert c.get("/users/me").status_code == 401


def test_password_is_hashed_at_rest(tmp_path: Path) -> None:
    app = _app(tmp_path)
    with TestClient(app) as c:
        _register(c)
    with app.state.db.connect() as conn:
        stored = conn.execute("SELECT password_hash FROM users").fetchone()[0]
    assert "password123" not in stored and stored.startswith("pbkdf2_sha256$")


def test_profile_update_and_public_view(tmp_path: Path) -> None:
    with TestClient(_app(tmp_path)) as c:
        _, auth = _register(c)
        r = c.patch("/users/me", json={"display_name": "Alice A", "bio": "hi"}, headers=auth)
        assert r.status_code == 200 and r.json()["displayName"] == "Alice A"
        pub = c.get("/users/alice").json()
        assert pub["bio"] == "hi" and "password_hash" not in pub
        assert c.get("/users/ghost").status_code == 404
        assert c.patch("/users/me", json={"bio": "x"}).status_code == 401


def test_upload_requires_auth_and_validates(tmp_path: Path) -> None:
    with TestClient(_app(tmp_path)) as c:
        _, auth = _register(c)
        assert c.post("/videos/upload", data={"caption": "x"}, files={"file": ("a.mp4", b"b", "video/mp4")}).status_code == 401
        empty = c.post("/videos/upload", data={"caption": "x"}, headers=auth, files={"file": ("a.mp4", b"", "video/mp4")})
        assert empty.status_code == 400
        bad = c.post("/videos/upload", data={"caption": "x"}, headers=auth, files={"file": ("a.txt", b"b", "text/plain")})
        assert bad.status_code == 415


def test_upload_attributes_owner_lists_videos_and_awards_badges(tmp_path: Path) -> None:
    with TestClient(_app(tmp_path)) as c:
        _, auth = _register(c)
        r = _upload(c, auth, topics="rodeo")
        assert r.status_code == 202
        vid = r.json()["video_id"]
        assert c.get(f"/videos/{vid}").json()["status"] == "ready"
        assert c.get("/videos/nope").status_code == 404

        videos = c.get("/users/alice/videos").json()
        assert [v["id"] for v in videos["items"]] == [vid]
        assert videos["items"][0]["author"] == "alice"

        profile = c.get("/users/alice").json()
        ids = {b["id"] for b in profile["badges"]}
        assert {"welcome", "first_upload", "rodeo_rider"} <= ids
        assert profile["videoCount"] == 1

        # Idempotent: another upload doesn't duplicate badges.
        _upload(c, auth)
        again = c.get("/users/alice").json()
        assert len(again["badges"]) == len({b["id"] for b in again["badges"]})
        assert again["videoCount"] == 2


def test_user_videos_pagination_and_isolation(tmp_path: Path) -> None:
    with TestClient(_app(tmp_path)) as c:
        _, a = _register(c, "alice")
        _, b = _register(c, "bobby")
        for _ in range(3):
            _upload(c, a)
        _upload(c, b)
        p1 = c.get("/users/alice/videos", params={"limit": 2}).json()
        assert len(p1["items"]) == 2 and p1["next_cursor"] == "2"
        p2 = c.get("/users/alice/videos", params={"limit": 2, "cursor": "2"}).json()
        assert len(p2["items"]) == 1 and p2["next_cursor"] is None
        assert all(v["author"] == "alice" for v in p1["items"] + p2["items"])


def test_engagement_badges_awarded_to_owner(tmp_path: Path) -> None:
    with TestClient(_app(tmp_path)) as c:
        _, auth = _register(c)
        vid = _upload(c, auth).json()["video_id"]
        for _ in range(10):
            c.post("/events", json={"video_id": vid, "event_type": "liked"})
        for _ in range(5):
            c.post("/events", json={"video_id": vid, "event_type": "saved"})
        ids = {b["id"] for b in c.get("/users/alice").json()["badges"]}
        assert {"crowd_favorite", "saved_gem"} <= ids


def test_badge_catalog(tmp_path: Path) -> None:
    with TestClient(_app(tmp_path)) as c:
        ids = {b["id"] for b in c.get("/badges").json()["badges"]}
        assert {"welcome", "first_upload", "rodeo_rider"} <= ids


def test_legacy_db_migration_adds_owner_column(tmp_path: Path) -> None:
    import sqlite3

    path = tmp_path / "old.db"
    conn = sqlite3.connect(path)
    conn.execute(
        "CREATE TABLE videos (id TEXT PRIMARY KEY, author TEXT NOT NULL, caption TEXT NOT NULL,"
        " topics_json TEXT NOT NULL DEFAULT '[]', playback_url TEXT NOT NULL, thumbnail_url TEXT,"
        " duration_ms INTEGER, content_score REAL NOT NULL DEFAULT 0.0,"
        " content_metrics_json TEXT NOT NULL DEFAULT '{}', likes INTEGER NOT NULL DEFAULT 0,"
        " saves INTEGER NOT NULL DEFAULT 0, completion_rate REAL NOT NULL DEFAULT 0.0,"
        " rewatch_ratio REAL NOT NULL DEFAULT 0.0, status TEXT NOT NULL DEFAULT 'ready',"
        " published_at TEXT NOT NULL)"
    )
    conn.commit()
    conn.close()
    app = create_app(db_path=path, media_dir=tmp_path / "m", uploads_dir=tmp_path / "u")
    with TestClient(app) as c:
        assert c.get("/feed").status_code == 200
        assert c.post("/auth/register", json={"username": "newbie", "password": "password123"}).status_code == 201


def test_recommended_creators_returns_three_topic_matched_creators(tmp_path: Path) -> None:
    with TestClient(_app(tmp_path)) as c:
        res = c.get("/creators/recommended", params={"topics": "rodeo", "limit": 3})
        assert res.status_code == 200
        creators = res.json()["creators"]
        assert len(creators) == 3
        assert all("rodeo" in creator["topics"] for creator in creators)


def test_recommended_creators_includes_db_authors_and_excludes_self(tmp_path: Path) -> None:
    with TestClient(_app(tmp_path)) as c:
        _, creator_auth = _register(c, "real_rodeo_star")
        _upload(c, creator_auth, topics="rodeo", caption="Live arena clip")

        _, new_user_auth = _register(c, "fresh_user")
        res = c.get(
            "/creators/recommended",
            params={"topics": "rodeo", "limit": 3},
            headers=new_user_auth,
        )
        assert res.status_code == 200
        usernames = [creator["username"] for creator in res.json()["creators"]]
        assert len(usernames) == 3
        assert "real_rodeo_star" in usernames
        assert "fresh_user" not in usernames

        # Signed-in creator should not be recommended to themselves.
        self_res = c.get(
            "/creators/recommended",
            params={"topics": "rodeo", "limit": 3},
            headers=creator_auth,
        )
        assert "real_rodeo_star" not in [
            creator["username"] for creator in self_res.json()["creators"]
        ]


def test_onboarding_and_follow_endpoints(tmp_path: Path) -> None:
    with TestClient(_app(tmp_path)) as c:
        body, auth = _register(c, "alice")
        assert body["user"]["onboardingCompleted"] is False
        assert body["user"]["preferredTopics"] == []
        assert body["user"]["following"] == []

        # Requires auth.
        assert (
            c.put("/users/me/onboarding", json={"topics": ["rodeo"]}).status_code == 401
        )

        # Complete onboarding with selected topics + followed creators.
        done = c.put(
            "/users/me/onboarding",
            json={
                "topics": ["rodeo", "vr"],
                "follow_usernames": ["bull_arena_live", "spatial_dev", "alice"],
            },
            headers=auth,
        )
        assert done.status_code == 200
        profile = done.json()
        assert profile["onboardingCompleted"] is True
        assert profile["preferredTopics"] == ["rodeo", "vr"]
        assert profile["following"] == ["bull_arena_live", "spatial_dev"]
        assert profile["followingCount"] == 2

        # Persists on GET /users/me.
        me = c.get("/users/me", headers=auth).json()
        assert me["onboardingCompleted"] is True
        assert me["preferredTopics"] == ["rodeo", "vr"]
        assert me["following"] == ["bull_arena_live", "spatial_dev"]

        # Follow and unfollow individual creators.
        assert c.post("/users/alice/follow", headers=auth).status_code == 400
        assert c.post("/users/neon_paws/follow", headers=auth).status_code == 200
        assert "neon_paws" in c.get("/users/me", headers=auth).json()["following"]
        assert c.delete("/users/neon_paws/follow", headers=auth).status_code == 200
        assert "neon_paws" not in c.get("/users/me", headers=auth).json()["following"]

