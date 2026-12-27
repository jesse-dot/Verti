# Deploying Verti (VPS or Raspberry Pi)

Both `backend/Dockerfile` (`python:3.12-slim` + `ffmpeg`) and `Dockerfile.web` (`ghcr.io/cirruslabs/flutter:stable` + `caddy:2-alpine`) support `linux/amd64` and `linux/arm64` (64-bit Raspberry Pi OS, Oracle Cloud ARM VMs, and x86_64 VPSs).

## Quick Start

1. Install Docker + the Compose plugin on your VPS or Raspberry Pi:
   ```bash
   curl -fsSL https://get.docker.com | sh
   sudo usermod -aG docker "$USER"   # log out and back in
   ```

2. Clone the repo and create `.env`:
   ```bash
   git clone https://github.com/jesse-dot/Verti.git
   cd Verti
   cp .env.example .env
   ```

3. Edit `.env` for your target:
   - **Raspberry Pi / LAN:**
     ```env
     SITE_ADDRESS=:80
     HTTP_PORT=8080
     HTTPS_PORT=8443
     VERTI_API_BASE_URL=http://<pi-ip-or-hostname>:8080/api
     ```
   - **Raspberry Pi + Tailscale Funnel (free public HTTPS, no domain needed):**
     ```env
     SITE_ADDRESS=:80
     HTTP_PORT=8080
     HTTPS_PORT=8443
     VERTI_API_BASE_URL=https://<machine>.<tailnet>.ts.net/api
     ```
     Then run `tailscale funnel --bg 8080`.
   - **VPS with a domain (automatic Let's Encrypt HTTPS):**
     Point an `A` record for `verti.yourdomain.com` to your VPS IP, open ports `80` and `443`, and set:
     ```env
     SITE_ADDRESS=verti.yourdomain.com
     HTTP_PORT=80
     HTTPS_PORT=443
     VERTI_API_BASE_URL=https://verti.yourdomain.com/api
     ```

4. Build and start:
   ```bash
   docker compose up -d --build
   ```

5. Verify:
   ```bash
   docker compose ps
   curl http://localhost:8080/api/health   # or https://verti.yourdomain.com/api/health
   ```

## Notes
- **Persistent storage:** SQLite (`verti.db`) and uploaded/transcoded media live in the `verti_data` Docker volume (`/data` inside `backend`). Back up `/data` before major upgrades.
- **Single worker:** The backend runs Uvicorn with `--workers 1` so SQLite writes and background `ffmpeg` tasks stay serialized.
- **Low-RAM Raspberry Pi (1–2 GB):** Building Flutter Web inside Docker can be slow on <4 GB RAM. Add a 2 GB swapfile or build on another machine and copy `build/web`.
- **Changing `VERTI_API_BASE_URL`:** Because Flutter bakes `--dart-define` values at compile time, rebuild the `web` service after changing it:
  ```bash
  docker compose up -d --build web
  ```
