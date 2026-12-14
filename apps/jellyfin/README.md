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
* remote access is provided through the gateway Tailscale node rather than Cloudflare Tunnel
* the Tailscale hostname resolves to the gateway Tailscale IP through a Cloudflare DNS-only A record
* Tailscale carries TLS through to Traefik, preserving the certificate issued for the `timopoly.com` hostname
* the Tailscale route does not use Authentik because Tailscale membership and Jellyfin application authentication protect it
* the local route remains protected with `${TRAEFIK_AUTH_MIDDLEWARE}`
* no direct HTTP port exposure
* not present in Cloudflare Tunnel ingress

---

## Container

* `jellyfin`

Image:

* `jellyfin/jellyfin:latest`

---

## Routing

Access:

* Tailscale clients: `https://jellyfin.tailscale.timopoly.com` (Jellyfin authentication, no Authentik)
* Local web UI: `https://${APP_HOST}.${LOCAL_DOMAIN}` (Authentik)

Traefik forwards traffic to container port `8096`.

The `jellyfin.tailscale.timopoly.com` route intentionally omits the shared
Authentik middleware. Configure browsers and native clients with that hostname
and sign in with a Jellyfin account. Devices must be connected to the Tailscale
tailnet; public DNS resolves the hostname to a `100.x` Tailscale address that is
not routable from the public internet.

### Prerequisites

* the gateway Tailscale node must be authenticated and running
* `TAILSCALE_AUTHKEY` must be set in `shared/.env.secrets`
* Cloudflare DNS must contain a DNS-only `A` record for
  `jellyfin.tailscale.timopoly.com` pointing to the gateway Tailscale IPv4 address
* the record must not be proxied and the hostname must not be present in
  Cloudflare Tunnel ingress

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

---

## Notes

* `JELLYFIN_PublishedServerUrl` advertises the Tailscale-only remote URL
* the Tailscale route bypasses Authentik and still requires application-level Jellyfin authentication
* Tailscale ACLs should restrict the intended users or devices to the gateway node on HTTPS port 443
* DLNA is not enabled in this repo-native stack because the Jellyfin docs require host networking for DLNA, which is outside the normal repo policy
* UDP autodiscovery is also not exposed by default; clients should connect with the configured hostname
* startup was verified with `stack doctor jellyfin`; the earlier `/config/log` permission crash was resolved by removing the forced `user:` override
