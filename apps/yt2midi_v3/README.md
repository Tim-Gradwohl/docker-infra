# yt2midi_v3

## Purpose

yt2midi_v3 provides a **YouTube → MIDI pipeline**:

* download audio from YouTube
* transcribe audio to MIDI using GPU (Transkun)
* expose a web interface for user interaction

---

## Architecture

Two-container design:

* `ui` → nginx static frontend
* `api` → backend (CUDA + transcription)

Flow:

User
→ UI (nginx)
→ API
→ yt-dlp download
→ Transkun processing (GPU)
→ output files

---

## Containers

* `ui` → nginx static frontend
* `api` → FastAPI backend with GPU transcription

---

## GPU

Enabled via Docker Compose:

```text id="q4r2ab"
gpus: all
```

Base image:

```text id="8h6n4c"
nvidia/cuda:11.8.0-runtime-ubuntu22.04
```

Notes:

* requires working NVIDIA setup in Docker
* designed for Pascal (GTX 1060 compatible)

---

## Build

The API image uses the `./api` build context and `apps/yt2midi_v3/api/Dockerfile`.
`yt-dlp` is pinned to `2026.10.21` in `apps/yt2midi_v3/api/requirements.txt` for
reproducible downloads.

---

## Networking

Networks:

* `internal` → UI ↔ API communication
* `proxy` → Traefik routing

---

## Routing

Defined via Traefik labels.

Parameterized:

```text id="0q7vwe"
${APP_ID}
${APP_HOST}
```

Examples:

```text id="0ppr4v"
Host(${APP_HOST}.${PUBLIC_DOMAIN})
Host(${APP_HOST}.${LOCAL_DOMAIN})
Host(${APP_HOST}.${TAILSCALE_DOMAIN})
```

Access:

* public: https://${APP_HOST}.${PUBLIC_DOMAIN}
* local: https://${APP_HOST}.${LOCAL_DOMAIN}
* tailnet: https://${APP_HOST}.${TAILSCALE_DOMAIN}/ (Tailscale Service)

All three routes use `${TRAEFIK_AUTH_MIDDLEWARE}`.

---

## Configuration

### Stack name

```text id="v2e7uy"
name: ${APP_ID}
```

→ allows reuse across environments

---

### Timezone

```text id="b5gkdi"
TZ=${TZ:-Europe/Berlin}
```

---

### Traefik

```text id="y7a0o3"
${TRAEFIK_CERTRESOLVER:-cloudflare}
```

---

## Storage

Bind mounts:

```text id="h7x0yq"
/mnt/d/Docker/yt2midi_v3/data/in
/mnt/d/Docker/yt2midi_v3/data/out
```

Mapped to:

* `/data/in`
* `/data/out`

Purpose:

* input files
* generated MIDI/audio outputs

Generated job files are written to `/mnt/d/Docker/yt2midi_v3/data/out/<job-id>/`.

---

## Operations

### Deploy / update

```bash id="e1e8f2"
stack up yt2midi_v3
```

### Rebuild after dependency or Dockerfile changes

```bash
stack up yt2midi_v3 --build
```

### Logs

```bash id="d7a3b1"
stack logs yt2midi_v3
```

---

## Exposure Model

* no direct port exposure
* all traffic via Traefik
* optional WAN via Cloudflare Tunnel

---

## Workflow

1. User submits YouTube URL
2. yt-dlp downloads audio
3. Transkun processes audio (GPU)
4. MIDI output generated
5. files available for download

---

## Debugging

### Service not reachable

Check:

* containers running
* attached to `proxy` network
* Traefik labels correct

---

### GPU not working

Check:

* `docker info | grep -i nvidia`
* container has GPU access
* correct CUDA image

---

### Processing fails

Check:

* logs from API container
* input/output directories writable
* disk space available

---

## Failure Modes

### Slow or failed transcription

Cause:

* GPU not available → CPU fallback
* incorrect CUDA setup

---

### Files not generated

Cause:

* permission issue in bind mounts
* failed yt-dlp download

---

## Notes

* compute-heavy workload
* depends on GPU availability for performance
* parameterized for portability across stacks

---

## References

* Gateway → `gateway/README.md`
* Ingress → `docs/architecture/ingress-cloudflare-traefik.md`
* System context → `ai-context.md`
