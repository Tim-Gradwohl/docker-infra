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
* remote access is provided through host-level Tailscale Serve in Ubuntu WSL2 rather than Cloudflare Tunnel
* MagicDNS publishes the Docker host as `docker.liger-lydian.ts.net`
* Tailscale Serve terminates HTTPS with a Tailscale-managed certificate and forwards HTTP to Traefik's localhost-only `tailscale` entrypoint
* Traefik routes the `/jellyfin` path to the shared Jellyfin backend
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

* Tailscale clients: `https://docker.liger-lydian.ts.net/jellyfin` (Jellyfin authentication, no Authentik)
* Local web UI: `https://${APP_HOST}.${LOCAL_DOMAIN}/jellyfin` (Authentik; root redirects to `/jellyfin`)

Tailscale Serve terminates TLS and forwards requests to the Traefik `tailscale`
entrypoint. Traefik matches
`Host(docker.liger-lydian.ts.net) && PathPrefix(/jellyfin)` and forwards the full
path to container port `8096`. Jellyfin's server `BaseUrl` must be set to
`/jellyfin`; the prefix is not stripped. Because `BaseUrl` is server-wide, the
Authentik-protected local route also uses `/jellyfin` and redirects its root URL
there.

The tailnet route intentionally omits the shared Authentik middleware.
Configure browsers and native clients with the `/jellyfin` URL and sign in with
a Jellyfin account. Devices must be connected to the Tailscale tailnet;
MagicDNS resolves the hostname to the Tailscale node address, which is not
routable from the public internet.

### Prerequisites

* Tailscale runs on the Ubuntu 24.04 WSL2 host and is authenticated as `docker`
* MagicDNS and HTTPS certificates are enabled for the tailnet
* Tailscale Serve forwards `https://docker.liger-lydian.ts.net` to
  `http://127.0.0.1:8080`
* `TAILSCALE_HOSTNAME=docker` and `TAILSCALE_DOMAIN=liger-lydian.ts.net` are set
  in `shared/.env.global`
* Jellyfin's `BaseUrl` is set to `/jellyfin`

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

Verify host Tailscale Serve from the Ubuntu host or another tailnet device:

```bash
tailscale serve status
curl -I https://docker.liger-lydian.ts.net/jellyfin
```

---

## Notes

* `JELLYFIN_PublishedServerUrl` advertises `https://docker.liger-lydian.ts.net/jellyfin`
* the tailnet route bypasses Authentik and still requires application-level Jellyfin authentication
* Tailscale ACLs should restrict the intended users or devices to the Docker host on HTTPS port 443
* Tailscale Serve terminates TLS for the tailnet route; Traefik's `tailscale` entrypoint is HTTP-only and bound to `127.0.0.1`
* DLNA is not enabled in this repo-native stack because the Jellyfin docs require host networking for DLNA, which is outside the normal repo policy
* UDP autodiscovery is also not exposed by default; clients should connect with the configured hostname
* startup was verified with `stack doctor jellyfin`; the earlier `/config/log` permission crash was resolved by removing the forced `user:` override
