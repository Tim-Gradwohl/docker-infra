# Jellyfin

## Purpose

Jellyfin provides a self-hosted media server UI for browsing and streaming the local media library.

This stack adapts the official container guidance to the repo's Traefik-first model.

Configured libraries:

* Movies -> `/movies` from `/mnt/d/Torrent/Movies`
* Anime -> `/anime` from `/mnt/d/Torrent/Anime`
* Shows -> `/shows` from `/mnt/d/Torrent/Shows`

---

## Stack Class

Tailnet-only remote app with an Authentik-protected LAN route.

Reason:

* routed through Traefik on `proxy`
* remote access is provided through a dedicated Tailscale Service hosted by the `gateway_tailscale` sidecar rather than Cloudflare Tunnel
* the Service hostname is `jellyfin.liger-lydian.ts.net`
* the Tailscale Service terminates HTTPS with a Tailscale-managed certificate and forwards HTTP to Traefik's internal `tailscale` entrypoint
* Traefik routes the Service hostname at root to the shared Jellyfin backend
* the Tailscale route does not use Authentik because Tailscale membership and Jellyfin application authentication protect it
* the local route remains protected with `${TRAEFIK_AUTH_MIDDLEWARE}`
* no direct HTTP port exposure
* no Cloudflare DNS, certificate, or Tunnel dependency for the tailnet route

---

## Container

* `jellyfin`

Image:

* `jellyfin/jellyfin:latest`

---

## Routing

Access:

* Tailscale clients: `https://jellyfin.liger-lydian.ts.net/` (Jellyfin authentication, no Authentik)
* Local web UI: `https://${APP_HOST}.${LOCAL_DOMAIN}/` (Authentik)

The Tailscale Service terminates TLS and forwards requests to the Traefik `tailscale`
entrypoint. Traefik matches
`Host(jellyfin.liger-lydian.ts.net)` and forwards the root path to container
port `8096`. Jellyfin's server `BaseUrl` must be empty (or `/`); no subpath
prefix is used.

The tailnet route intentionally omits the shared Authentik middleware.
Configure browsers and native clients with the root URL and sign in with a
Jellyfin account. Devices must be connected to the Tailscale tailnet; the
Tailscale Service hostname resolves only within the tailnet.

### Prerequisites

* the `gateway_tailscale` sidecar is running as a tagged Tailscale Service host
* the `jellyfin` Tailscale Service is defined and approved
* the Service is defined in `gateway/tailscale/serve.json` and forwards
  `https://jellyfin.liger-lydian.ts.net` to `http://gateway_traefik:8080`
* `TAILSCALE_AUTHKEY` is set in `shared/.env.secrets`
* `TAILSCALE_DOMAIN=liger-lydian.ts.net` is set in `shared/.env.global`
* Jellyfin's `BaseUrl` is empty or `/`

---

## Storage

Bind mounts:

* `./data/config` -> `/config`
* `./data/cache` -> `/cache`
* `/mnt/d/Torrent/Movies` -> `/movies` (read-only)
* `/mnt/d/Torrent/Anime` -> `/anime` (read-only)
* `/mnt/d/Torrent/Shows` -> `/shows` (read-only)

Notes:

* `./data/config` stores Jellyfin configuration and database state
* `./data/cache` stores cache/transcoding metadata
* `/movies`, `/anime`, and `/shows` are the host media libraries exposed to Jellyfin
* the stack runs with the image default user because the existing config/cache bind paths on this host are not writable by UID/GID `1000:1000`

---

## Operations

Deploy or update:

```bash
stack up gateway
stack up jellyfin
```

Show status:

```bash
stack ps jellyfin
```

View logs:

```bash
stack logs jellyfin
```

Validate:

```bash
stack validate jellyfin
```

Verify the Tailscale Service configuration, then test it from another tailnet
device:

```bash
docker exec gateway_tailscale tailscale serve status
curl -I https://jellyfin.liger-lydian.ts.net/
```

---

## Notes

* `JELLYFIN_PublishedServerUrl` advertises `https://jellyfin.liger-lydian.ts.net`
* the tailnet route bypasses Authentik and still requires application-level Jellyfin authentication
* Tailscale ACLs/grants should restrict the intended users or devices to `svc:jellyfin`
* the Tailscale Service terminates TLS; Traefik's `tailscale` entrypoint is HTTP-only and reachable only over the Docker `proxy` network
* the `docker.liger-lydian.ts.net` node name remains for host administration/SSH, not application traffic
* DLNA is not enabled in this repo-native stack because the Jellyfin docs require host networking for DLNA, which is outside the normal repo policy
* UDP autodiscovery is also not exposed by default; clients should connect with the configured hostname
* startup was verified with `stack doctor jellyfin`; the earlier `/config/log` permission crash was resolved by removing the forced `user:` override
