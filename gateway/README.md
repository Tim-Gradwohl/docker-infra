# Gateway (Traefik)

## Purpose

The gateway stack provides the **single ingress point** for all HTTP(S) traffic.

Responsibilities:

* Reverse proxy (Traefik)
* TLS termination (Let's Encrypt / Cloudflare DNS-01)
* Routing to services via Docker labels
* Authentication enforcement (Authentik ForwardAuth)
* Integration with Cloudflare Tunnel
* Tailnet-only ingress through Tailscale

---

## Architecture

Traffic flow:

Internet
→ Cloudflare Edge
→ Cloudflare Tunnel (`cloudflared`)
→ Traefik (`gateway_traefik`)
→ Target service

LAN:

AdGuard DNS
→ Traefik
→ Target service

Key properties:

* Single entrypoint for all services
* No direct container exposure
* Host-based routing only

---

## Components

### Traefik

Container:

* `gateway_traefik`

Image:

* `traefik:v3`

Providers:

* Docker (labels)
* File provider (dynamic config)

### Tailscale

Container:

* `gateway_tailscale`

Role:

* owns the shared gateway network namespace
* accepts tailnet TCP connections on port 443
* forwards those raw TLS connections to Traefik on the private `tailscale`
  entrypoint at port 8443
* preserves the TLS connection so Traefik continues to serve the certificate for
  the requested `timopoly.com` hostname

Tailscale runs in userspace networking mode because this WSL2 host does not
provide `/dev/net/tun`. Traefik uses `network_mode: service:tailscale`, allowing
Tailscale's raw TCP forwarder to reach Traefik through `127.0.0.1:8443`.

The shared Tailscale container also owns the gateway's host ports 80 and 443 and
retains the `gateway_traefik` network alias for Cloudflare Tunnel origin
compatibility.

---

## Entrypoints

* `web` → :80

  * Redirects to HTTPS

* `websecure` → :443

  * Primary entrypoint
  * TLS enabled

* `tailscale` → :8443

  * Private entrypoint reachable only inside the gateway network namespace
  * Tailscale forwards raw TCP/443 connections here
  * Only explicitly routed tailnet hostnames use this entrypoint

---

## TLS

* ACME DNS-01 via Cloudflare
* Wildcard certificates supported
* Storage:

  * `/home/tim/stacks/gateway/acme/acme.json`

Notes:

* Internal Docker traffic may use Traefik default cert
* `cloudflared` uses `noTLSVerify=true` internally

---

## Networking

Attached networks:

* `proxy` (required for routing)

Rules:

* All routed services must join `proxy`
* Traefik must see containers via Docker provider

---

## Routing Model

* Defined via Docker labels on services
* Uses host-based routing:

Example:

```text
Host(service.${PUBLIC_DOMAIN})
```

Requirements for routing:

* `traefik.enable=true`
* correct `traefik.docker.network=proxy`
* correct service port

---

## Authentication (Authentik)

* Implemented via ForwardAuth middleware
* Uses `authentik_proxy` (outpost)

Global middleware:

```text
${TRAEFIK_AUTH_MIDDLEWARE}
```

Rules:

* Do NOT apply auth to Authentik itself
* Outpost endpoints must route to `authentik_proxy`
* HTTPS must be enforced before auth flow

---

## Cloudflare Tunnel

Container:

* `cloudflared`

Role:

* exposes services externally without opening ports
* forwards traffic to Traefik over Docker network

Key properties:

* token-based tunnel
* ingress controlled in Cloudflare dashboard
* default deny (404)

## Tailscale DNS-only Ingress

Tailscale hostnames remain in Cloudflare DNS but use a DNS-only `A` record
instead of Cloudflare Tunnel or Cloudflare proxying:

```text
jellyfin.tailscale.timopoly.com A <gateway Tailscale IPv4>
```

The record must be grey-cloud/DNS-only. A proxied record cannot reach a
Tailscale `100.x` address.

Traffic flow:

```text
Tailscale client
-> gateway_tailscale :443
-> raw TCP forward
-> Traefik tailscale entrypoint :8443
-> service
```

The hostname is not added to Cloudflare Tunnel ingress. Tailscale ACLs provide
network-level access control; app-level authentication remains the
responsibility of the routed service.

### Required Tailscale secret

Set a reusable, non-ephemeral Tailscale auth key in `shared/.env.secrets`:

```dotenv
TAILSCALE_AUTHKEY=tskey-auth-...
```

The node hostname defaults to `TAILSCALE_HOSTNAME` from
`shared/.env.global`. The persistent raw TCP forwarding configuration lives in
`gateway/tailscale/serve.json`.

---

## Dynamic Configuration

Location:

```text
/home/tim/stacks/gateway/dynamic/
```

Examples:

* middlewares
* TLS settings
* shared config

Important:

* `watch=false`
* requires Traefik restart after changes

---

## Operations

### Deploy / restart

```bash
stack up gateway
```

After the first authenticated start, read the gateway Tailscale address:

```bash
docker exec gateway_tailscale tailscale ip -4
```

Use that address for DNS-only hostname records. Disable key expiry for this
long-running gateway node in the Tailscale admin console so remote access does
not stop for reauthentication.

### Logs

```bash
stack logs gateway
```

### Restart after config change

```bash
docker restart gateway_traefik
```

---

## Debugging

### Route returns 404

Check:

* container running
* attached to `proxy` network
* correct Traefik labels
* Traefik logs

---

### Authentik login fails (400)

Cause:

* HTTP/HTTPS mismatch

Fix:

* enable Cloudflare "Always Use HTTPS"

---

### Service not reachable

Check:

* service port matches Traefik config
* router rule correct
* container healthy

---

## Security Model

* Only Traefik exposed externally
* No direct container ports
* Auth enforced at proxy layer
* LAN-only services use IP allowlist middleware
* Tailscale ingress is private to the configured tailnet
* Tailscale preserves the Traefik TLS certificate by forwarding port 443 without
  terminating TLS

---

## Constraints

* Docker Compose only (no Swarm/K8s)
* WSL2 environment
* Single host deployment
* NAT / Cloudflare Tunnel for public access
* Tailscale for private remote-to-home access

---

## References

* Architecture → `docs/architecture/`
* Auth → `docs/architecture/authentik.md`
* Ingress → `docs/architecture/ingress-cloudflare-traefik.md`
* Debug → `docs/runbooks/`
* System context → `ai-context.md`

