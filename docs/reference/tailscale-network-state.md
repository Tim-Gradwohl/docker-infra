# Tailscale And Tailnet Network State

## Purpose

Use this reference when continuing work on Tailscale, Tailscale Services, or the
network boundary between Ubuntu WSL2, Docker Desktop, Traefik, and Cloudflare.

Checked-in Compose and policy files remain the source of truth. Verify host and
admin-console state with the commands below rather than assuming it from this
document.

---

## Architecture

* Tailscale runs on the Ubuntu 24.04 WSL2 host as node `docker`.
* Application traffic uses one Tailscale Service per app or UI, each with its
  own MagicDNS hostname: `<service>.liger-lydian.ts.net`.
* Each Tailscale Service terminates HTTPS with a Tailscale-managed certificate
  and forwards HTTP to Traefik's localhost-only `tailscale` entrypoint at
  `http://127.0.0.1:8080`.
* Traefik matches the exact Service hostname at root. No `PathPrefix`,
  `StripPrefix`, or application `BaseUrl` is required.
* Existing Cloudflare DNS-01 certificates and Cloudflare Tunnel/LAN routes
  remain unchanged.
* `docker.liger-lydian.ts.net` is no longer an application URL. It remains the
  host node's MagicDNS name for administration and Tailscale SSH.

Tailnet traffic path:

```text
Tailscale client
-> MagicDNS: <service>.liger-lydian.ts.net
-> Tailscale Service :443 (TLS termination)
-> Traefik tailscale entrypoint 127.0.0.1:8080 (HTTP)
-> target service
```

---

## Tailscale Service Inventory

| Service | Tailnet URL | Stack / UI | Application auth |
| :--- | :--- | :--- | :--- |
| `svc:gitea` | `https://gitea.liger-lydian.ts.net/` | `apps/gitea` | Gitea |
| `svc:homeassistant` | `https://homeassistant.liger-lydian.ts.net/` | `apps/homeassistant` | Home Assistant |
| `svc:immich` | `https://immich.liger-lydian.ts.net/` | `apps/immich` | Authentik |
| `svc:jellyfin` | `https://jellyfin.liger-lydian.ts.net/` | `apps/jellyfin` | Jellyfin |
| `svc:landing` | `https://landing.liger-lydian.ts.net/` | `apps/landing` | Authentik |
| `svc:metube` | `https://metube.liger-lydian.ts.net/` | `apps/metube` | Authentik |
| `svc:nextcloud` | `https://nextcloud.liger-lydian.ts.net/` | `apps/nextcloud` | Nextcloud |
| `svc:nodecast-tv` | `https://nodecast-tv.liger-lydian.ts.net/` | `apps/nodecast-tv` | Authentik |
| `svc:paperless` | `https://paperless.liger-lydian.ts.net/` | `apps/paperless` | Authentik |
| `svc:paperless-ai` | `https://paperless-ai.liger-lydian.ts.net/` | `apps/paperless` | Authentik |
| `svc:paperless-gpt` | `https://paperless-gpt.liger-lydian.ts.net/` | `apps/paperless` | Authentik |
| `svc:paperless-llm` | `https://paperless-llm.liger-lydian.ts.net/` | `apps/paperless` | Authentik |
| `svc:qbittorrent` | `https://qbittorrent.liger-lydian.ts.net/` | `apps/qbittorrentvpn` | Authentik |
| `svc:syncthing` | `https://syncthing.liger-lydian.ts.net/` | `apps/syncthing` | Authentik |
| `svc:transkun` | `https://transkun.liger-lydian.ts.net/` | `apps/transkun` | Authentik |
| `svc:yt2midi` | `https://yt2midi.liger-lydian.ts.net/` | `apps/yt2midi` | Authentik |
| `svc:yt2midi-v2` | `https://yt2midi-v2.liger-lydian.ts.net/` | `apps/yt2midi_v2` | Authentik |
| `svc:yt2midi-v3` | `https://yt2midi-v3.liger-lydian.ts.net/` | `apps/yt2midi_v3` | Authentik |
| `svc:ytptube` | `https://ytptube.liger-lydian.ts.net/` | `apps/ytptube` | Authentik |

Tailscale Service hostnames are excluded from per-app `service.meta.json`.
That metadata remains scoped to public and local hostnames used by the
Cloudflare-backed landing catalog.

---

## Current Migration Status

* The `docker` node is tagged with `tag:docker-services`.
* Tailscale policy defines `tag:docker-services`, `tag:docker-service`, the
  Service auto-approver, and SSH access to the tagged host.
* Active Services:

  ```text
  svc:gitea
  svc:jellyfin
  ```

* `gitea` and `jellyfin` have been redeployed with their Tailscale Service
  routes and verified from a tailnet client.
* Jellyfin `BaseUrl` has been reset to empty and its local route is back at root.
* Pending Service creation/advertisement and stack redeployment:

  ```text
  homeassistant
  immich
  landing
  metube
  nextcloud
  nodecast-tv
  paperless
  paperless-ai
  paperless-gpt
  paperless-llm
  qbittorrent
  syncthing
  transkun
  yt2midi
  yt2midi-v2
  yt2midi-v3
  ytptube
  ```

* The `paperless` stack is currently stopped; its four Services are pending.
* The legacy node-level `https://docker.liger-lydian.ts.net` Serve mapping
  remains configured but has no application routes. Remove it after all
  remaining Services are active.

---

## Source Of Truth

* `shared/.env.global`: `TAILSCALE_DOMAIN=liger-lydian.ts.net`
* `gateway/compose.yml`: Traefik HTTP-only `tailscale` entrypoint and port 8080
* app `compose.yml` files: public, local, and per-app Tailscale Service routers
* `docs/policies/compose-contract.md`: default public/local/tailnet app template
* `docs/policies/routing-contract.md`: tailnet routing requirements
* `docs/checklists/new-stack.md`: new-app procedure for all three routes
* `docs/reference/known-exceptions.md`: application auth exceptions

---

## Host And Admin Setup

Tailscale Services require a tag-based Service host and admin-console Service
definitions.

### 1. Tag the Docker host

Define or allow a host tag such as `tag:docker-services` in the tailnet policy
file, then convert the `docker` node to a tagged identity:

```bash
sudo tailscale up \
  --hostname=docker \
  --accept-dns=false \
  --ssh \
  --advertise-tags=tag:docker-services \
  --force-reauth
```

Run this from the local Ubuntu WSL terminal, not over Tailscale SSH, because
reauthentication briefly disconnects the tailnet connection and may require a
browser login.

Tagged devices are not user-owned, so the existing `autogroup:self` SSH rule
will no longer match. Add an SSH rule/check-mode grant for
`tag:docker-services`, and verify Tailscale SSH from another tailnet device
before removing local access.

### 2. Define and approve Services

In the Tailscale admin console, create one Service per row in the inventory
above with endpoint `tcp:443`. Services can be tagged for auto-approval.

Example auto-approver:

```json
"autoApprovers": {
  "services": {
    "tag:docker-service": ["tag:docker-services"]
  }
}
```

If auto-approval is not configured, approve the `docker` host advertisement on
each Service page. Services may also need an access grant for the intended
users/devices.

### 3. Configure Service forwarding

Run once on the Ubuntu host after the Services are defined:

```bash
for svc in \
  gitea homeassistant immich jellyfin landing metube nextcloud \
  nodecast-tv paperless paperless-ai paperless-gpt paperless-llm \
  qbittorrent syncthing transkun yt2midi yt2midi-v2 yt2midi-v3 ytptube
do
  sudo tailscale serve --service="svc:${svc}" --https=443 http://127.0.0.1:8080
done
```

Tailscale automatically provisions and renews the HTTPS certificate for each
Service hostname. No Cloudflare DNS or ACME configuration is involved.

Verify:

```bash
tailscale serve status
tailscale status --json | jq '.Self.CapMap."service-host"'
```

After per-Service routes are working, remove the old node-level Serve mapping:

```bash
sudo tailscale serve --https=443 off
```

The `docker` node remains available for administration and Tailscale SSH.

### 4. Cut over the repositories

For each remaining Service:

1. Define and approve the Service.
2. Advertise it from Ubuntu with `tailscale serve`.
3. Run `stack up <stack>` to recreate the app with its Service route.
4. Test the Service URL from another tailnet peer.
5. Confirm the existing Cloudflare and LAN routes are unchanged.

Jellyfin's `BaseUrl` has already been reset to empty, and the `gitea` and
`jellyfin` stacks have been redeployed. Remove the legacy node-level
`docker.liger-lydian.ts.net` Serve mapping after the remaining Services are
active.

---

## New App Pattern

```yaml
labels:
  - traefik.enable=true
  - traefik.docker.network=proxy
  - traefik.http.routers.myapp-tailscale.rule=Host(`myapp.${TAILSCALE_DOMAIN}`)
  - traefik.http.routers.myapp-tailscale.entrypoints=tailscale
  - traefik.http.routers.myapp-tailscale.middlewares=${TRAEFIK_AUTH_MIDDLEWARE:?TRAEFIK_AUTH_MIDDLEWARE is required}
  - traefik.http.routers.myapp-tailscale.service=myapp
  - traefik.http.services.myapp.loadbalancer.server.port=8080
```

Rules:

* Use one unique Tailscale Service hostname per routed app/UI.
* Do not add TLS or certificate-resolver labels; the Tailscale Service
  terminates TLS.
* Do not use `PathPrefix`, `StripPrefix`, or application base-path settings.
* Define and approve the Tailscale Service before deploying the route.
* Use the shared Authentik middleware unless omission is documented as a known
  exception.

---

## Critical Constraints

* Docker Desktop runs containers outside the Ubuntu WSL2 network namespace. Do
  not bind Traefik to the host's Tailscale IP.
* A curl from the Ubuntu host to a Service hostname can hit Docker Desktop's
  wildcard 443 listener. Test Service URLs from another tailnet peer, such as
  Windows `curl.exe`.
* Each app gets its own Service hostname and root path; do not reintroduce a
  shared application hostname with path prefixes.
* Do not create Cloudflare DNS records or Cloudflare certificates for Tailscale
  Service routes.
* Tailnet routes that use Authentik still redirect to `auth.timopoly.com`,
  which remains served through Cloudflare. Transport and certificates are
  Cloudflare-independent, but proxy-layer authentication is not until Authentik
  is exposed through a tailnet Service or an app exemption is documented.
* `/etc/tmpfiles.d/tailscale-tun.conf` persists `/dev/net/tun`:

  ```text
  d /dev/net 0755 root root -
  c /dev/net/tun 0600 root root - 10:200
  ```

* The Windows Task Scheduler task `Start Ubuntu WSL for Tailscale` starts Ubuntu
  and `tailscaled` at logon. Verify it after the next Windows reboot.

---

## Migration Cleanup Completed

* Removed the containerized `gateway_tailscale` service and
  `gateway_tailscale-state` volume.
* Deleted `gateway/tailscale/serve.json`.
* Removed the obsolete `jellyfin.tailscale.timopoly.com` Cloudflare DNS-only
  record.
* Deleted the old `jellyfin-tailscale` tailnet node.
* Removed the unused `TAILSCALE_AUTHKEY` from `shared/.env.secrets`.
