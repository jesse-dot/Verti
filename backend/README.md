# Verti Backend Ingestion & Feed API

FastAPI + SQLite backend providing cursor-paginated video feeds, custom user accounts, first-time onboarding & creator recommendations, follows, profiles, badges, authenticated multipart video uploads (`ffmpeg` 9:16 H.264/AAC MP4 faststart + JPEG thumbnail + optional `rodeo` scoring via `tools/score_ride.py`), static media serving, and interaction telemetry recording.

## Prerequisites
- Python 3.12+
- `ffmpeg` and `ffprobe` on `PATH` (for real media transcoding; unit tests stub these out)

## Setup
From the repository root:
```bash
python3 -m venv .venv
source .venv/bin/activate
pip install -r backend/requirements.txt
```

## Run Locally
```bash
uvicorn backend.app:app --reload --host 0.0.0.0 --port 8000
```

> Use `--workers 1` in production so SQLite writes and FastAPI `BackgroundTasks` stay serialized.

Optional environment variables:
- `VERTI_DB_PATH` — path to SQLite database file (default: `backend/data/verti.db`)
- `VERTI_MEDIA_DIR` — directory for transcoded clips & thumbnails served at `/media` (default: `backend/data/media`)
- `VERTI_UPLOADS_DIR` — staging directory for raw uploads (default: `backend/data/uploads`)

## API Endpoints

Authenticated endpoints require `Authorization: Bearer <token>` (tokens are returned by register/login, stored SHA-256 hashed, 30-day expiry; passwords use PBKDF2-HMAC-SHA256).

### Feed, Uploads & Telemetry
| Method | Path | Notes |
| --- | --- | --- |
| GET | `/health` | Liveness check |
| GET | `/feed?topic=&cursor=&limit=10` | Cursor-paginated feed `{items, next_cursor}` matching Flutter `VideoItem.fromJson` |
| POST | `/videos/upload` | **Auth required**; multipart `file`, `caption`, `topics`; author = signed-in user; returns `202` `{job_id, video_id, status, topics}` (400 empty, 413 >200 MB, 415 non-video) |
| GET | `/videos/{video_id}` | Processing status (`processing` / `ready` / `failed`) |
| POST | `/events` | Records interaction telemetry (`watch_time_ms`, `completed`, `rewatched`, `liked`, `saved`) and re-evaluates owner badges |
| GET | `/media/clips/<id>.mp4` & `/media/thumbs/<id>.jpg` | Static transcoded clips and poster thumbnails |

### Accounts, Onboarding, Follows, Profiles & Badges
| Method | Path | Notes |
| --- | --- | --- |
| POST | `/auth/register` | `{username, password, display_name?}` → `201` `{token, user}`; `409` duplicate, `422` invalid |
| POST | `/auth/login` | `{username, password}` → `{token, user}`; `401` on bad credentials |
| POST | `/auth/logout` | **Auth required**; `204`, revokes the presented token |
| GET / PATCH | `/users/me` | **Auth required**; PATCH `{display_name?, bio?}` |
| PUT | `/users/me/onboarding` | **Auth required**; `{topics, follow_usernames}` saves preferred topics, follows creators, and marks onboarding complete |
| GET | `/creators/recommended?topics=&limit=3` | Returns up to `limit` creators matched to `topics` (DB authors + curated fallback; excludes signed-in user) |
| POST / DELETE | `/users/{username}/follow` | **Auth required**; follow or unfollow a creator |
| GET | `/users/{username}` | Public profile with stats, preferred topics, following list, and badges |
| GET | `/users/{username}/videos?cursor=&limit=10` | Cursor-paginated clips by user |
| GET | `/badges` | Full badge catalog |

Badges: `welcome`, `first_upload`, `creator_10`, `rodeo_rider`, `crowd_favorite` (10 likes), `saved_gem` (5 saves). Awards are idempotent. Existing databases are migrated automatically (`videos.owner_id`, `users.onboarding_completed`).

## Connect the Flutter App
Pass the backend URL at launch with `--dart-define`:
```bash
flutter run --dart-define=VERTI_API_BASE_URL=http://127.0.0.1:8000
```
If `VERTI_API_BASE_URL` is omitted, the Flutter app falls back to `MockFeedRepository` and `MockAccountRepository`.

## Run Backend Tests
```bash
pytest backend/tests
```
