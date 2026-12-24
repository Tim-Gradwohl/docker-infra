# Tailscale And Tailnet Network State

## Purpose

Use this reference when continuing work on Tailscale, Tailscale Services, or the
network boundary between Ubuntu WSL2, Docker Desktop, Traefik, and Cloudflare.

Checked-in Compose and policy files remain the source of truth. Verify host and
admin-console state with the commands below rather than assuming it from this
document.

---

## Architecture

* The Ubuntu 24.04 WSL2 host runs `tailscaled` as node `docker` for
  administration and Tailscale SSH. It must not host application Services or
  bind HTTPS on port 443.
* The `gateway_tailscale` container in the `gateway` Compose stack is the
  tagged Tailscale Service host. It runs in userspace networking mode with a
  persistent state volume.
* Application traffic uses one Tailscale Service per app or UI, each with its
  own MagicDNS hostname: `<service>.liger-lydian.ts.net`.
* Each Tailscale Service terminates HTTPS with a Tailscale-managed certificate
  and forwards HTTP to Traefik's internal `tailscale` entrypoint at
  `http://gateway_traefik:8080` over the Docker `proxy` network.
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
-> gateway_tailscale :443 (TLS termination)
-> Docker proxy network
-> Traefik tailscale entrypoint gateway_traefik:8080 (HTTP)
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

### Kopia Node-Sharing Nodes

The `apps/kopia` stack runs dedicated tailnet nodes outside the shared
`gateway_tailscale` Service-host model:

| Node | Member | Forwarding |
| :--- | :--- | :--- |
| `kopia-tim` | Tim | tailnet TCP 443 -> internal `kopia-tim:51515` |
| `kopia-katharina` | Katharina | tailnet TCP 443 -> internal `kopia-katharina:51515` |

Each node is a tagged `tag:kopia` userspace Tailscale sidecar with its own
persistent state and a private Docker network shared only with its Kopia
container. The nodes are shared individually to each family member's Tailscale
account, not into the homelab tailnet.

The nodes are excluded from the Tailscale Service inventory and
`service.meta.json`; they are not routed through Traefik. Verify the server
tailnet grants allow `autogroup:shared` to `tag:kopia` only on TCP port 443.

---

## Current Migration Status

* The `docker` host node is tagged with `tag:docker-services` and retains
  Tailscale SSH for administration.
* Tailscale policy defines `tag:docker-services`, `tag:docker-service`, the
  Service auto-approver, and SSH access to the tagged host.
* `gateway_tailscale` is the tagged Service-host sidecar configured in
  `gateway/compose.yml`.
* Active Services:

  ```text
  svc:gitea
  svc:jellyfin
  ```

* `gitea` and `jellyfin` are configured in
  `gateway/tailscale/serve.json` and verified from the Windows tailnet peer.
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
* The host-level `https://docker.liger-lydian.ts.net` Serve mapping and host
  Service advertisements are retired. The `docker` node itself and Tailscale
  SSH remain enabled.

---

## Source Of Truth

* `shared/.env.global`: `TAILSCALE_DOMAIN=liger-lydian.ts.net`
* `shared/.env.secrets`: `TAILSCALE_AUTHKEY` for the tagged `gateway_tailscale`
  Service-host identity
* `gateway/compose.yml`: Traefik, the internal HTTP-only `tailscale` entrypoint
  on port 8080, and the `gateway_tailscale` sidecar
* `gateway/tailscale/serve.json`: Tailscale Service hostnames and their internal
  Traefik upstream
* app `compose.yml` files: public, local, and per-app Tailscale Service routers
* `docs/policies/compose-contract.md`: default public/local/tailnet app template
* `docs/policies/routing-contract.md`: tailnet routing requirements
* `docs/checklists/new-stack.md`: new-app procedure for all three routes
* `docs/reference/known-exceptions.md`: application auth exceptions

---

## Host And Admin Setup

Tailscale Services require a tag-based sidecar identity and admin-console
Service definitions. The host `docker` node remains the dedicated SSH and
administration node.

### 1. Keep the host node for administration and SSH

Define or allow a host tag such as `tag:docker-services` in the tailnet policy
file. Keep the Ubuntu host configured as a tagged administration node:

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

The host node must not run `tailscale serve` for application Services or for
`https://docker.liger-lydian.ts.net`. Those mappings belong to the gateway
sidecar. Keep the host TUN configuration because Tailscale SSH continues to use
it:

```text
d /dev/net 0755 root root -
c /dev/net/tun 0600 root root - 10:200
```

Apply `/etc/tmpfiles.d/tailscale-tun.conf` with:

```bash
sudo systemd-tmpfiles --create /etc/tmpfiles.d/tailscale-tun.conf
```

### 2. Authenticate the gateway sidecar

Create a non-ephemeral Tailscale auth key tagged `tag:docker-services` and add
it to `shared/.env.secrets`:

```dotenv
TAILSCALE_AUTHKEY=tskey-auth-...
```

Deploy the gateway stack:

```bash
stack up gateway
```

The sidecar authenticates as a distinct node (`gateway-tailscale`), persists
state in the `gateway_tailscale-state` volume, and uses userspace networking.
It needs no privileged mode, host networking, or `/dev/net/tun`.

### 3. Define and approve Services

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

If auto-approval is not configured, approve the `gateway-tailscale` host
advertisement on each Service page. Services may also need an access grant for
the intended users/devices.

### 4. Configure Service forwarding

Add each Service to `gateway/tailscale/serve.json` with its Service hostname and
the internal Traefik upstream:

```json
"svc:jellyfin": {
  "TCP": {
    "443": {
      "HTTPS": true
    }
  },
  "Web": {
    "jellyfin.liger-lydian.ts.net:443": {
      "Handlers": {
        "/": {
          "Proxy": "http://gateway_traefik:8080"
        }
      }
    }
  }
}
```

Recreate the gateway stack after changing `serve.json`:

```bash
stack up gateway
```

Containerboot applies the Serve configuration and auto-advertises each defined
Service. Tailscale automatically provisions and renews the HTTPS certificate
for each Service hostname. No Cloudflare DNS or ACME configuration is involved.

Verify:

```bash
stack ps gateway
docker exec gateway_tailscale tailscale serve status
docker exec gateway_tailscale tailscale status --json | jq '.Self.CapMap."service-host"'
```

### 5. Retire the host application mappings

After the sidecar routes are verified from another tailnet peer, remove the
host's application Service and node-level HTTPS mappings:

```bash
sudo tailscale serve clear svc:jellyfin
sudo tailscale serve clear svc:gitea
sudo tailscale serve --https=443 off
```

These commands do not remove the `docker` node, its MagicDNS name, or Tailscale
SSH. Verify that `tailscale status` still shows `docker` and that SSH remains
available.

### 6. Cut over application stacks

For each additional Service:

1. Define and approve the Service.
2. Add it to `gateway/tailscale/serve.json`.
3. Run `stack up <stack>` to recreate the app with its Service route.
4. Run `stack up gateway` to apply the Service host configuration.
5. Test the Service URL from another tailnet peer.
6. Confirm the existing Cloudflare and LAN routes are unchanged.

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
* Add the Service to `gateway/tailscale/serve.json` with upstream
  `http://gateway_traefik:8080`.
* Define and approve the Tailscale Service before deploying the route.
* Use the shared Authentik middleware unless omission is documented as a known
  exception.

---

## Critical Constraints

* Docker Desktop publishes Traefik on the WSL host's wildcard `*:443` listener.
  Do not host application Tailscale Services on the Ubuntu host on port 443;
  keep that listener in the `gateway_tailscale` container namespace.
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
* `/etc/tmpfiles.d/tailscale-tun.conf` persists `/dev/net/tun` for the host
  `tailscaled` node used by Tailscale SSH:

  ```text
  d /dev/net 0755 root root -
  c /dev/net/tun 0600 root root - 10:200
  ```

* The Windows Task Scheduler task `Start Ubuntu WSL for Tailscale` starts Ubuntu
  and the host `tailscaled` at logon. Verify both host SSH and the
  `gateway_tailscale` container after the next Windows reboot.

---

## Host Cutover State

* The legacy host-level `https://docker.liger-lydian.ts.net` Serve mapping and
  host Service advertisements are retired.
* The `docker` node remains available for Tailscale SSH and administration.
* Removed the obsolete `jellyfin.tailscale.timopoly.com` Cloudflare DNS-only
  record.
* Deleted the old `jellyfin-tailscale` tailnet node.
