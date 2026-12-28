# Verti

An open-source, cross-platform short-form vertical video platform built with **Flutter**, **`media_kit`**, and **FastAPI**.

- **Live Web Demo (offline/mock mode):** https://jesse-dot.github.io/Verti/

## Features

- **Vertical Video Feed:** Full-bleed vertical feed on mobile (`< 600px`) and a centered 9:16 stage with a pinned topic sidebar on desktop/web (`>= 600px`), backed by a single shared 3-slot `PlayerPool` (`media_kit`), double-tap likes, mute toggle, debounced mouse-wheel navigation, and keyboard shortcuts (`↑` / `↓`, `Space`, `M`).
- **Topics & Pure-Dart Ranking (`FeedRanker`):** Per-topic scoring profiles with telemetry weights (recency half-life, completion rate, rewatch ratio, likes, saves, and normalized content scores) and preserved per-topic scroll position.
- **Custom User Accounts & First-Time Onboarding:**
  - PBKDF2-HMAC-SHA256 password hashing and hashed bearer-token sessions.
  - Two-step first-time setup on registration: pick the topics you want to see, then get **3 tailored creator recommendations** to follow based on those topics.
  - Chosen topics are prioritized at the front of the feed topic bar.
- **Profiles, Follows & Badges:** Public user profiles with stats, bio editing, preferred topics, followed creators, uploaded clips, and automatic idempotent badges (`Welcome`, `First Upload`, `Prolific Creator`, `Rodeo Rider`, `Crowd Favorite`, `Saved Gem`).
- **Authenticated Video Uploads & Media Pipeline:** Multipart video uploads transcoded in the background via `ffmpeg` to 9:16 H.264/AAC MP4 (`faststart`) with JPEG poster frames and optional motion/intensity scoring for `rodeo` clips.
- **Offline / Mock Mode:** When `VERTI_API_BASE_URL` is unset, the Flutter app automatically runs against built-in mock repositories so you can test the feed, accounts, onboarding, profiles, and badges without running a backend.

## Topics & Scoring Profiles

| Topic ID | Display Name | Scoring Profile |
| --- | --- | --- |
| `rodeo` | Mechanical Bull & Rodeo | `motionAndIntensity` |
| `fursuits` | Fursuits | `freshVelocity` |
| `tech_tinkering` | Tech Tinkering | `savesAndDepth` |
| `gaming` | Gaming | `balanced` |
| `vr` | VR | `savesAndDepth` |

## Repository Structure

```text
lib/
  models/          Immutable domain models (VideoItem, FeedTopic, ScoringProfile, UserProfile, SuggestedCreator)
  data/            Repositories (Mock + HTTP), ApiClient, AccountController, PlayerPool, pure-Dart FeedRanker
  screens/         FeedScreen, AuthScreen, OnboardingScreen, ProfileScreen, UploadScreen, widgets/
backend/
  app.py           FastAPI app factory, CORS, /media static serving
  db.py            SQLite schema & automatic migrations
  accounts.py      Password hashing, bearer tokens, profiles, topics, follows
  badges.py        Badge catalog & idempotent award engine
  recommendations.py Topic-based creator recommendation engine
  media_pipeline.py Async ffmpeg 9:16 transcoder & poster extractor
  routes/          Feed, upload, telemetry, auth, onboarding, profile, and badge endpoints
deploy/            Caddyfile & VPS / Raspberry Pi deployment guide
test/              Flutter unit & widget tests
backend/tests/     FastAPI pytest suite (with stubbed ffmpeg & scorer)
```

## Quick Start

### 1. Frontend Only (Offline / Mock Mode)
```bash
flutter pub get
flutter run -d chrome    # or -d macos / -d windows / -d linux
```

### 2. Full Stack Locally (Flutter + FastAPI Backend)
Start the backend (requires Python 3.12+ and `ffmpeg`/`ffprobe` for real uploads):
```bash
python3 -m venv .venv
source .venv/bin/activate
pip install -r backend/requirements.txt
uvicorn backend.app:app --reload --host 0.0.0.0 --port 8000
```

Run Flutter pointing at the local backend:
```bash
flutter run -d chrome --dart-define=VERTI_API_BASE_URL=http://127.0.0.1:8000
```

See [backend/README.md](backend/README.md) for the full API reference and environment variables.

### 3. Deploy with Docker Compose (VPS or Raspberry Pi)
Multi-arch (`linux/amd64` + `linux/arm64`) Dockerfiles and a Caddy reverse proxy are included:
```bash
cp .env.example .env
# Edit .env with your domain (VPS) or LAN IP / Tailscale Funnel URL (Raspberry Pi)
docker compose up -d --build
```

See [deploy/README.md](deploy/README.md) for VPS (automatic Let's Encrypt HTTPS) and Raspberry Pi / Tailscale Funnel setup steps.

### 4. Static Web Hosting (GitHub Pages)
Pushes to `main` automatically build and deploy Flutter Web via [.github/workflows/deploy-web.yml](.github/workflows/deploy-web.yml). To connect the GitHub Pages frontend to a live backend, set the `VERTI_API_BASE_URL` repository variable under **Settings → Secrets and variables → Actions → Variables**.

## Verification & Tests

```bash
# Flutter static analysis & tests
dart analyze
flutter test

# Backend test suite
pytest backend/tests
```
