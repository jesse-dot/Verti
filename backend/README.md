# Verti Backend Ingestion & Feed API

FastAPI + SQLite backend providing cursor-paginated video feeds, multipart upload ingestion (`ffmpeg` 9:16 H.264/AAC MP4 faststart + JPEG thumbnail + optional `rodeo` scoring via `tools/score_ride.py`), static media serving, and interaction telemetry recording.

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

Optional environment variables:
- `VERTI_DB_PATH` — path to SQLite database file (default: `backend/data/verti.db`)
- `VERTI_MEDIA_DIR` — directory for transcoded clips & thumbnails served at `/media` (default: `backend/data/media`)
- `VERTI_UPLOADS_DIR` — staging directory for raw uploads (default: `backend/data/uploads`)

## Endpoints
- `GET /health` — liveness check
- `GET /feed?topic=rodeo&cursor=0&limit=10` — returns `{ "items": [...], "next_cursor": "..." }` matching Flutter `VideoItem.fromJson`
- `POST /videos/upload` — multipart upload (`file`, `author`, `caption`, `topics`); returns `202` with `job_id` / `video_id`
- `POST /events` — records interaction telemetry (`watch_time_ms`, `completed`, `rewatched`, `liked`, `saved`)
- `GET /media/clips/<id>.mp4` & `GET /media/thumbs/<id>.jpg` — static media assets

## Connect the Flutter App
Pass the backend URL at launch with `--dart-define`:
```bash
flutter run --dart-define=VERTI_API_BASE_URL=http://127.0.0.1:8000
```
If `VERTI_API_BASE_URL` is omitted, the Flutter app falls back to `MockFeedRepository`.

## Run Backend Tests
```bash
pytest backend/tests
```

## Accounts, profiles, badges (auth)

Authenticated endpoints use `Authorization: Bearer <token>` (tokens are returned by register/login, stored hashed, 30-day expiry; passwords use PBKDF2-HMAC-SHA256).

| Method | Path | Notes |
| --- | --- | --- |
| POST | `/auth/register` | `{username, password, display_name?}` → 201 `{token, user}`; 409 duplicate, 422 invalid |
| POST | `/auth/login` | `{username, password}` → `{token, user}`; 401 on bad credentials |
| POST | `/auth/logout` | 204, revokes the presented token |
| GET / PATCH | `/users/me` | PATCH `{display_name?, bio?}` |
| GET | `/users/{username}` | public profile: stats + badges |
| GET | `/users/{username}/videos?cursor=&limit=` | cursor-paginated clips (same shape as `/feed`) |
| GET | `/badges` | badge catalog |
| POST | `/videos/upload` | **requires auth**; multipart `file`, `caption`, `topics`; author = signed-in user; 400 empty, 413 >200MB, 415 non-video |
| GET | `/videos/{id}` | processing status (`processing`/`ready`/`failed`) |

Badges: `welcome`, `first_upload`, `creator_10`, `rodeo_rider`, `crowd_favorite` (10 likes), `saved_gem` (5 saves). Awards are idempotent. Existing databases are migrated automatically (`videos.owner_id`).

Run tests: `pytest backend/tests`.
