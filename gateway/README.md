# Gateway (Traefik)

## Purpose

The gateway stack provides the **single ingress point** for all HTTP(S) traffic.

Responsibilities:

* Reverse proxy (Traefik)
* TLS termination (Let's Encrypt / Cloudflare DNS-01 for public and LAN routes)
* Routing to services via Docker labels
* Authentication enforcement (Authentik ForwardAuth)
* Integration with Cloudflare Tunnel
* Tailnet-only ingress through host-level Tailscale Services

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
→ Tailscale Service (TLS termination)
→ Traefik `tailscale` entrypoint (`127.0.0.1:8080`, HTTP)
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

### Tailscale (host-level)

Tailscale does not run in the `gateway` Compose project. It runs in Ubuntu 24.04
under WSL2 so its lifecycle is independent of Jellyfin and the Docker gateway.

Role:

* runs as a tagged Tailscale Service host on the Ubuntu WSL2 node `docker`
* serves one MagicDNS hostname per app: `<service>.liger-lydian.ts.net`
* terminates tailnet HTTPS with a Tailscale-managed certificate for each Service
* forwards HTTP from each Service to Traefik's localhost-only `tailscale`
  entrypoint at `127.0.0.1:8080`

The node name `docker.liger-lydian.ts.net` remains available for host
administration and Tailscale SSH; it is not used for application traffic.

The Ubuntu distribution must be started at Windows sign-in and run
`tailscaled`. Normal TUN networking is preferred so Tailscale SSH works with
standard host networking.

Traefik does not bind to the host's Tailscale interface. Docker Desktop runs
containers in a separate network namespace, so Tailscale Services reach Traefik
through the localhost-only published port instead.

---

## Entrypoints

* `web` → :80

  * Redirects to HTTPS

* `websecure` → :443

  * Primary entrypoint
  * TLS enabled

* `tailscale` → :8080

  * HTTP-only entrypoint published only on `127.0.0.1`
  * Host-level Tailscale Services are the only intended callers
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
* Traefik publishes port 8080 only on `127.0.0.1` for host Tailscale Services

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
and forwards plain HTTP to Traefik on `127.0.0.1:8080`:

```text
Tailscale client
-> MagicDNS: <service>.liger-lydian.ts.net
-> Tailscale Service :443 (TLS termination)
-> Traefik tailscale entrypoint 127.0.0.1:8080 (HTTP)
-> service
```

Tailscale Service hostnames do not use Cloudflare DNS, Cloudflare Tunnel ingress, or
the Cloudflare ACME resolver. Tailscale ACLs provide network-level access
control; app-level authentication remains the responsibility of the routed
service.

### Host configuration

Enable HTTPS certificates and MagicDNS for the tailnet in the Tailscale admin
console. This WSL2 kernel has the `tun` module available but does not currently
expose `/dev/net/tun`; create the device and persist it with `systemd-tmpfiles`:

```bash
sudo mkdir -p /dev/net
sudo mknod /dev/net/tun c 10 200
sudo chmod 600 /dev/net/tun
```

Create `/etc/tmpfiles.d/tailscale-tun.conf` with:

```text
d /dev/net 0755 root root -
c /dev/net/tun 0600 root root - 10:200
```

Apply it with `sudo systemd-tmpfiles --create /etc/tmpfiles.d/tailscale-tun.conf`,
then configure the Ubuntu host:

```bash
sudo tailscale up --hostname=docker --accept-dns=false --ssh --advertise-tags=tag:docker-services --force-reauth
sudo tailscale serve --service=svc:jellyfin --https=443 http://127.0.0.1:8080
tailscale serve status
```

Run the tagging command from the local WSL terminal, not over Tailscale SSH.
The `docker` node must be a tagged Service host. Define and approve each
Service in the Tailscale admin console, and update SSH ACLs because a tagged
node no longer matches `autogroup:self`. Repeat the `tailscale serve` command
for each Service listed in
`docs/reference/tailscale-network-state.md`. Disable key expiry for this
long-running host node.

Configure Windows Task Scheduler to start the Ubuntu distribution at sign-in
and ensure `tailscaled` is running. For example, run the following action at
log on:

```text
C:\Windows\System32\wsl.exe -d Ubuntu --exec /usr/bin/systemctl start tailscaled
```

`TAILSCALE_DOMAIN` in `shared/.env.global` defines the Service hostname suffix.
The container-only `TAILSCALE_AUTHKEY` is no longer used by the gateway and has
been removed from `shared/.env.secrets`.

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
* Traefik's HTTP-only `tailscale` entrypoint is published only on `127.0.0.1`

---

## Constraints

* Docker Compose only (no Swarm/K8s)
* WSL2 environment
* Single host deployment
* NAT / Cloudflare Tunnel for public access
* Host-level Tailscale Services in Ubuntu WSL2 for private remote-to-home access

---

## References

* Architecture → `docs/architecture/`
* Auth → `docs/architecture/authentik.md`
* Ingress → `docs/architecture/ingress-cloudflare-traefik.md`
* Tailscale/network state → `docs/reference/tailscale-network-state.md`
* Debug → `docs/runbooks/`
* System context → `ai-context.md`

