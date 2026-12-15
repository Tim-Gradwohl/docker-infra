# qBittorrentVPN

## Purpose

Run qBittorrent behind PIA WireGuard using Gluetun.

## Components

* gluetun
* qbittorrent
* pia-pf
* pf-writer
* port-sync

## Enforcement

network_mode: service:gluetun

→ ensures VPN-only traffic

## Routing

* public: `https://qbittorrent.${PUBLIC_DOMAIN}`
* local: `https://qbittorrent.${LOCAL_DOMAIN}`
* tailnet: `https://qbittorrent.${TAILSCALE_DOMAIN}/` (Tailscale Service)

All three routes use `${TRAEFIK_AUTH_MIDDLEWARE}`.

## Failure mode

Dead WireGuard tunnel

See:
../../docs/runbooks/qbittorrentvpn-recovery.md

