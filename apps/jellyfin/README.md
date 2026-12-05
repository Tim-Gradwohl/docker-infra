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

Public app with Authentik-protected web routes and a direct-auth native-client route.

Reason:

* routed through Traefik on `proxy`
* the public web and local routes are protected with `${TRAEFIK_AUTH_MIDDLEWARE}`
* the dedicated native-client hostname authenticates directly against Jellyfin because ForwardAuth interferes with native app login flows
* no direct HTTP port exposure
* routed on `${PUBLIC_DOMAIN}`, `${LOCAL_DOMAIN}`, and a native-client hostname

---

## Container

* `jellyfin`

Image:

* `jellyfin/jellyfin:latest`

---

## Routing

Access:

* Web UI: `https://${APP_HOST}.${PUBLIC_DOMAIN}` (Authentik)
* Local web UI: `https://${APP_HOST}.${LOCAL_DOMAIN}` (Authentik)
* Native clients: `https://${APP_HOST}-app.${PUBLIC_DOMAIN}` (Jellyfin authentication)

Traefik forwards traffic to container port `8096`.

The native-client route intentionally omits the shared Authentik middleware.
Configure native clients with the `-app` hostname and sign in with a Jellyfin
account.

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

* `JELLYFIN_PublishedServerUrl` advertises the Authentik-protected public web URL; clients that need direct Jellyfin authentication should explicitly use the `-app` hostname
* the `-app` route bypasses Authentik only for Jellyfin native-client compatibility and still requires application-level Jellyfin authentication
* DLNA is not enabled in this repo-native stack because the Jellyfin docs require host networking for DLNA, which is outside the normal repo policy
* UDP autodiscovery is also not exposed by default; clients should connect with the configured hostname
* startup was verified with `stack doctor jellyfin`; the earlier `/config/log` permission crash was resolved by removing the forced `user:` override
