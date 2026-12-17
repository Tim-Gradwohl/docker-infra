# Gateway (Traefik)

## Purpose

The gateway stack provides the **single ingress point** for all HTTP(S) traffic.

Responsibilities:

* Reverse proxy (Traefik)
* TLS termination (Let's Encrypt / Cloudflare DNS-01 for public and LAN routes)
* Routing to services via Docker labels
* Authentication enforcement (Authentik ForwardAuth)
* Integration with Cloudflare Tunnel
* Tailnet-only ingress through a dedicated Tailscale Service-host sidecar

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

Tailnet:

Tailscale client
→ MagicDNS (`<service>.liger-lydian.ts.net`)
→ `gateway_tailscale` Service host (TLS termination)
→ Traefik `tailscale` entrypoint (`gateway_traefik:8080`, HTTP)
→ Target service

Key properties:

* Single entrypoint for all services
* No direct container exposure
* Host-based routing for public and LAN services
* Per-app Tailscale Service hostnames for tailnet services at root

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

### Tailscale Service host (gateway sidecar)

Container:

* `gateway_tailscale`

Image:

* `tailscale/tailscale:stable`

Role:

* runs as a tagged Tailscale Service host in userspace networking mode
* uses a dedicated persistent state volume and tagged
  `TAILSCALE_AUTHKEY` from `shared/.env.secrets`
* reads `gateway/tailscale/serve.json` and advertises the configured Services
* serves one MagicDNS hostname per app: `<service>.liger-lydian.ts.net`
* terminates tailnet HTTPS with a Tailscale-managed certificate for each Service
* forwards HTTP to `gateway_traefik:8080` over the Docker `proxy` network

The Ubuntu WSL2 host continues to run its own `tailscaled` as node `docker` for
administration and Tailscale SSH. The host node must not advertise application
Services or bind HTTPS on port 443.

Docker Desktop publishes Traefik on the host's wildcard `*:443` listener. Keeping
Tailscale's Service listener inside the `gateway_tailscale` container avoids the
host port conflict while preserving `docker.liger-lydian.ts.net` for SSH.

---

## Entrypoints

* `web` → :80

  * Redirects to HTTPS

* `websecure` → :443

  * Primary entrypoint
  * TLS enabled

* `tailscale` → :8080

  * HTTP-only entrypoint reachable only over the Docker `proxy` network
  * `gateway_tailscale` is the only intended caller
  * Not published on the host
  * TLS is terminated by each Tailscale Service before forwarding here
  * Tailnet services use unique per-app Service hostnames at root

---

## TLS

* ACME DNS-01 via Cloudflare for public and LAN routes
* Wildcard certificates supported
* Storage:

  * `/home/tim/stacks/gateway/acme/acme.json`

Notes:

* Tailscale Services terminate TLS for each `<service>.liger-lydian.ts.net`
  hostname using a Tailscale-managed certificate; tailnet routes do not request
  Cloudflare certificates
* Internal Docker traffic may use Traefik default cert
* `cloudflared` uses `noTLSVerify=true` internally

---

## Networking

Attached networks:

* `proxy` (required for routing)

Rules:

* All routed services must join `proxy`
* Traefik must see containers via Docker provider
* Traefik publishes host ports 80 and 443 for LAN ingress while retaining the
  `gateway_traefik` proxy-network alias for Cloudflare Tunnel
* Traefik does not publish port 8080; `gateway_tailscale` reaches it internally
  through `gateway_traefik:8080` on `proxy`

---

## Routing Model

* Defined via Docker labels on services
* Uses host-based routing:

Example:

```text
Host(service.${PUBLIC_DOMAIN})
```

Tailnet services use dedicated per-app Tailscale Service hostnames:

```text
Host(jellyfin.liger-lydian.ts.net)
```

Each app is served from the root of its own Service hostname.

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

## Tailscale Services Ingress

Tailscale Services publish one HTTPS hostname per app or UI:

```text
jellyfin.liger-lydian.ts.net
immich.liger-lydian.ts.net
homeassistant.liger-lydian.ts.net
```

Each Tailscale Service terminates HTTPS with a certificate managed by Tailscale
and forwards plain HTTP to Traefik on `gateway_traefik:8080`:

```text
Tailscale client
-> MagicDNS: <service>.liger-lydian.ts.net
-> gateway_tailscale :443 (TLS termination)
-> Docker proxy network
-> Traefik tailscale entrypoint gateway_traefik:8080 (HTTP)
-> service
```

Tailscale Service hostnames do not use Cloudflare DNS, Cloudflare Tunnel ingress, or
the Cloudflare ACME resolver. Tailscale ACLs provide network-level access
control; app-level authentication remains the responsibility of the routed
service.

### Host configuration

Enable HTTPS certificates and MagicDNS for the tailnet in the Tailscale admin
console. Configure and approve each Service in the admin console with endpoint
`tcp:443`; approve the `gateway-tailscale` host identity when no auto-approver
is configured.

Create a non-ephemeral Tailscale auth key tagged `tag:docker-services` and add
it to `shared/.env.secrets`:

```dotenv
TAILSCALE_AUTHKEY=tskey-auth-...
```

Add the Service to `gateway/tailscale/serve.json`, then deploy:

```bash
stack up gateway
```

Verify the sidecar:

```bash
stack ps gateway
docker exec gateway_tailscale tailscale serve status
docker exec gateway_tailscale tailscale status --json | jq '.Self.CapMap."service-host"'
```

The host `tailscaled` remains node `docker` for administration and Tailscale
SSH. Keep its normal TUN networking and `/etc/tmpfiles.d/tailscale-tun.conf`
configuration. After the sidecar is verified from another tailnet peer, retire
only the host's application Service and HTTPS mappings:

```bash
sudo tailscale serve clear svc:jellyfin
sudo tailscale serve clear svc:gitea
sudo tailscale serve --https=443 off
```

Do not remove or reauthenticate the host `docker` node, and do not disable
Tailscale SSH.

Configure Windows Task Scheduler to start the Ubuntu distribution at sign-in
and ensure the host `tailscaled` is running. For example, run the following
action at logon:

```text
C:\Windows\System32\wsl.exe -d Ubuntu --exec /usr/bin/systemctl start tailscaled
```

`TAILSCALE_DOMAIN` in `shared/.env.global` defines the Service hostname suffix.
`gateway/tailscale/serve.json` contains the currently enabled Service hostnames
and must be updated when a Service is added or renamed.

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
* Tailscale Services ingress is private to the configured tailnet
* Tailscale Services terminate TLS with Tailscale-managed certificates
* `gateway_tailscale` publishes no host ports and uses userspace networking
* Traefik's HTTP-only `tailscale` entrypoint is reachable only on `proxy`

---

## Constraints

* Docker Compose only (no Swarm/K8s)
* WSL2 environment
* Single host deployment
* NAT / Cloudflare Tunnel for public access
* A `gateway_tailscale` Service-host sidecar for private remote-to-home access
* Host-level Tailscale in Ubuntu WSL2 retained for Tailscale SSH and administration

---

## References

* Architecture → `docs/architecture/`
* Auth → `docs/architecture/authentik.md`
* Ingress → `docs/architecture/ingress-cloudflare-traefik.md`
* Tailscale/network state → `docs/reference/tailscale-network-state.md`
* Debug → `docs/runbooks/`
* System context → `ai-context.md`

