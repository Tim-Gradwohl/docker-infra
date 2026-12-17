# Routing Contract

This document defines the routing rules for services in this repository.

It complements:
- `AGENTS.md`
- `docs/policies/compose-contract.md`
- `docs/runbooks/public-app-publish.md`
- `docs/runbooks/debug-traefik.md`

The goal is to make routing behavior deterministic for humans and AI agents.

---

## Purpose

Use this contract when:

- adding a new routed service
- changing a hostname
- modifying Traefik labels
- deciding whether a service is public, LAN-only, or internal-only
- debugging routing or middleware behavior

---

## Routing model

This repository uses Traefik as the single HTTP(S) entrypoint.

Typical paths:

### Public app path

Client -> Cloudflare DNS -> cloudflared -> Traefik -> middleware -> target service

### LAN-only app path

Client -> LAN DNS / local hostname -> Traefik -> middleware -> target service

### Tailnet-only app path

Tailscale client -> MagicDNS (`<service>.<tailnet>.ts.net`) ->
`gateway_tailscale` Service host (TLS termination) -> Traefik HTTP-only tailnet
entrypoint on `gateway_traefik:8080` -> target service

Requirements:

- Application Service hosting runs in the `gateway_tailscale` container rather
  than the Ubuntu host, avoiding Docker Desktop's host `*:443` listener; the
  host `tailscaled` node remains for administration and Tailscale SSH
- the `gateway_tailscale` identity uses a tag-based auth key and is approved as
  a Tailscale Service host
- each app uses a dedicated Tailscale Service with a unique MagicDNS hostname
  and a Tailscale-managed certificate
- the Tailscale Service terminates TLS and forwards HTTP to a dedicated Traefik
  entrypoint reachable only over the Docker `proxy` network
- services are matched by their full Service hostname at root; do not add
  `PathPrefix` or `StripPrefix`
- tailnet routes do not depend on Cloudflare DNS, Cloudflare Tunnel ingress, or
  the Cloudflare ACME resolver
- only intended tailnet services use the private entrypoint
- proxy-layer Authentik is optional only when documented as a known exception
  and Tailscale ACLs limit access to the intended users or devices

### Internal-only path

No end-user route. Service is reachable only by other containers or explicitly documented admin tooling.

New public apps are expected to expose all three routes by default: public,
local (`int`), and a per-app tailnet Service.

---

## Service classes

Every service must be classified before routing is added.

### 1. Public service

A public service is reachable from outside the LAN.

Requirements:

- routed through Traefik
- attached to `proxy`
- uses explicit `Host()` rule
- uses `websecure`
- uses TLS
- uses the intended certresolver
- uses the shared auth middleware unless explicitly exempted
- new public apps also include local and tailnet routes unless a documented exception applies

### 2. LAN-only service

A LAN-only service is reachable only from the local network.

Requirements:

- routed through Traefik unless explicitly documented otherwise
- attached to `proxy` if Traefik-routed
- uses local hostname rules
- uses LAN-only middleware where required
- must not be silently promoted to public exposure

### 3. Internal-only service

An internal-only service has no user-facing route.

Requirements:

- no public router labels
- no accidental `proxy` attachment
- no direct host exposure unless explicitly documented

---

## Core routing rules

### Rule 1 — All web traffic goes through Traefik

Do not expose web apps directly with `ports:` when Traefik is the intended entrypoint.

### Rule 2 — Labels belong on the routed service

Traefik labels must be placed on the container that Traefik actually forwards requests to.

Usually this is:
- the frontend/UI container for a web app
- a single app container for a standalone service

Do not place public labels on unrelated backends.

### Rule 3 — Routed services must join `proxy`

Any service with active Traefik labels must:

- join the external `proxy` network
- set `traefik.docker.network=proxy`

### Rule 4 — Backends stay off `proxy` by default

A backend/internal service must not join `proxy` unless there is a verified reason.

### Rule 5 — Host rules must be explicit

Use explicit host-based routing.

Preferred form:

```yaml
traefik.http.routers.${APP_ID}.rule=Host(`${APP_HOST}.${PUBLIC_DOMAIN}`)
```

Do not rely on vague or overly broad rules unless the service requires them and the reason is documented.

### Rule 6 — Public services use HTTPS

Public services must use:

- `entrypoints=websecure`
- `tls=true`
- the intended certificate resolver

### Rule 7 — Auth is handled by middleware

Protected services must use the shared authentication middleware through Traefik.

Do not implement ad hoc routing-time auth patterns when the shared middleware is the intended mechanism.

---

## Standard label patterns

### Public service pattern

```yaml
labels:
  - traefik.enable=true
  - traefik.docker.network=proxy
  - traefik.http.routers.${APP_ID}.rule=Host(`${APP_HOST}.${PUBLIC_DOMAIN}`)
  - traefik.http.routers.${APP_ID}.entrypoints=websecure
  - traefik.http.routers.${APP_ID}.tls=true
  - traefik.http.routers.${APP_ID}.tls.certresolver=${TRAEFIK_CERTRESOLVER:-cloudflare}
  - traefik.http.routers.${APP_ID}.middlewares=${TRAEFIK_AUTH_MIDDLEWARE:?TRAEFIK_AUTH_MIDDLEWARE is required}
  - traefik.http.services.${APP_ID}.loadbalancer.server.port=80
```

### Tailnet service pattern

```yaml
labels:
  - traefik.enable=true
  - traefik.docker.network=proxy
  - traefik.http.routers.${APP_ID}-tailscale.rule=Host(`${APP_HOST}.${TAILSCALE_DOMAIN}`)
  - traefik.http.routers.${APP_ID}-tailscale.entrypoints=tailscale
  - traefik.http.routers.${APP_ID}-tailscale.middlewares=${TRAEFIK_AUTH_MIDDLEWARE:?TRAEFIK_AUTH_MIDDLEWARE is required}
  - traefik.http.routers.${APP_ID}-tailscale.service=${APP_ID}
  - traefik.http.services.${APP_ID}.loadbalancer.server.port=80
```

Tailnet routes do not add `tls=true` or a `certresolver`; the Tailscale Service
terminates TLS before forwarding to the HTTP-only `tailscale` entrypoint. Each
application is served from the root of its own Service hostname, so no
`PathPrefix`, `StripPrefix`, or base-path configuration is required.

### LAN-only service pattern

```yaml
labels:
  - traefik.enable=true
  - traefik.docker.network=proxy
  - traefik.http.routers.${APP_ID}.rule=Host(`${APP_HOST}.${LOCAL_DOMAIN}`)
  - traefik.http.routers.${APP_ID}.entrypoints=web
  - traefik.http.routers.${APP_ID}.middlewares=lan-only@file
  - traefik.http.services.${APP_ID}.loadbalancer.server.port=8080
```

These are defaults. A stack may intentionally vary, but any exception should be documented.

---

## Router naming contract

Router names should derive from `APP_ID`.

Preferred pattern:

- router name: `${APP_ID}`
- service name: `${APP_ID}`

Rules:

- avoid random router names unrelated to the stack
- avoid multiple routers for a simple stack unless needed
- if multiple routers exist, use clear suffixes

Examples:

- `${APP_ID}`
- `${APP_ID}-http`
- `${APP_ID}-https`
- `${APP_ID}-tailscale`
- `${APP_ID}-auth-callback`

---

## Hostname contract

### Public hostnames

Public hostnames should follow the stack’s public naming convention.

Preferred pattern:

- `${APP_HOST}.${PUBLIC_DOMAIN}`

Rules:

- `APP_HOST` should be stable
- `APP_HOST` should match the intended Cloudflare hostname
- do not invent alternate hostnames unless documented

### Local hostnames

Local hostnames should follow the local naming convention.

Preferred pattern:

- `${APP_HOST}.${LOCAL_DOMAIN}`

Rules:

- do not point local services at public DNS unintentionally
- keep LAN naming consistent with local DNS policy
- a local hostname is not inherently LAN-restricted; use `lan-only@file` only when IP restriction is intended

### Tailnet hostnames

Each app has its own Tailscale Service hostname:

- `<tailscale-service>.${TAILSCALE_DOMAIN}`

Rules:

- use a unique Service name per routed app/UI; do not share one tailnet hostname
  across multiple apps
- route by exact `Host()` at the root; do not use `PathPrefix` or `StripPrefix`
- define the Service in `gateway/tailscale/serve.json`, then approve the tagged
  `gateway_tailscale` host in the Tailscale admin console
- do not create per-app Cloudflare DNS records or certificates for tailnet routes
- applications do not need base-path or subpath support

---

## Entrypoint contract

### Public services

Use:
- `websecure`

May also use an HTTP router only if the gateway intentionally performs redirect behavior and the pattern is already established.

### LAN-only services

Use:
- `web` or the repo’s LAN-specific entrypoint pattern, if defined

Do not assume LAN-only services need TLS unless the repo explicitly uses it for LAN routes.

### Tailnet services

Use:
- `tailscale`

This entrypoint is HTTP-only and reachable only from the `gateway_tailscale`
Service-host sidecar via `gateway_traefik:8080` on the Docker `proxy` network.

---

## TLS contract

For public services:

- `tls=true` must be present
- the configured certresolver must exist
- the hostname must match DNS and tunnel configuration

Rules:

- do not add TLS labels to a public route without using the correct entrypoint
- do not assume the default resolver name without checking env/config
- do not use placeholder resolvers in committed config

Tailnet routes must not set `tls=true` or a `certresolver`; the Tailscale
Service terminates TLS with a Tailscale-managed certificate.

---

## Middleware contract

### Shared auth middleware

Protected public services should use the shared auth middleware variable or the documented shared middleware chain.

Typical pattern:

```yaml
traefik.http.routers.${APP_ID}.middlewares=${TRAEFIK_AUTH_MIDDLEWARE:?TRAEFIK_AUTH_MIDDLEWARE is required}
```

### LAN-only middleware

LAN-only services should use the documented local-access middleware when appropriate.

Example:

```yaml
traefik.http.routers.${APP_ID}.middlewares=lan-only@file
```

### Middleware rules

- referenced middleware must exist
- provider suffix must be correct where required
- middleware order must be preserved when a chain is used
- do not mix public and LAN middleware patterns accidentally
- use the shared auth middleware on tailnet routes by default unless omission is documented as a known exception

---

## Authentik routing rules

Authentik has special routing constraints.

Rules:

- Authentik itself must not be protected by its own ForwardAuth middleware
- outpost/proxy endpoints must route correctly
- HTTPS must be working before auth handoff for public services
- do not apply the shared auth middleware to Authentik unless explicitly documented for a special path

Common failure symptom:
- login loops or immediate auth failure caused by wrong middleware placement

---

## Backend routing rules

Internal backends:

- should not carry Traefik labels
- should not be publicly routable by default
- should not be attached to `proxy` without verified need

If a backend must be directly routed:
- document why
- keep routing scoped to that service only

---

## Direct port exposure rules

Avoid `ports:` for Traefik-routed HTTP services.

Allowed only when:
- the service is intentionally non-Traefik
- the service uses a non-HTTP protocol that requires host exposure
- the reason is documented

Never use direct host ports as a shortcut to avoid fixing Traefik.

---

## Validation checklist

A routed service is valid only when:

- the correct service has the labels
- the routed service is on `proxy`
- `traefik.docker.network=proxy` is set
- the hostname matches the intended route
- the service port matches the real in-container listening port
- middleware references exist
- public routes use TLS and correct entrypoints
- new public apps include public, local, and tailnet routes unless an exception is documented
- tailnet routes use `entrypoints=tailscale`, a unique per-app Service hostname, and no TLS/certresolver or path-prefix labels
- internal-only services have no accidental public routing

---

## Common mistakes

### Labels on the wrong service

Symptom:
- route exists but points nowhere useful
- router loads but upstream behavior is wrong

Fix:
- move labels to the real route target

### Service missing `proxy`

Symptom:
- route may load but upstream fails
- Traefik cannot reach the container correctly

Fix:
- attach routed service to `proxy`
- set `traefik.docker.network=proxy`

### Wrong load balancer port

Symptom:
- 502 / 504 from Traefik

Fix:
- verify actual in-container listening port
- update `loadbalancer.server.port`

### Wrong hostname rule

Symptom:
- 404 through Traefik

Fix:
- verify exact `Host()` rule
- verify requested hostname matches DNS/tunnel config

### Wrong middleware

Symptom:
- login loop
- unexpected access behavior
- middleware not found

Fix:
- verify middleware name
- verify provider suffix
- verify service class and expected chain

### LAN service accidentally made public

Symptom:
- local service appears on public edge path

Fix:
- remove public hostname/routing
- restore LAN-only hostname and middleware
- verify Cloudflare/tunnel config is not pointing at it

---

## Debug order

When routing fails, use this order:

1. verify service is running
2. verify the correct service carries labels
3. verify `proxy` attachment
4. verify hostname rule
5. verify target port
6. verify middleware
7. verify Traefik logs
8. verify DNS / tunnel edge path

See `docs/runbooks/debug-traefik.md` for the detailed procedure.

---

## Exceptions

A routing exception is allowed only when:

- there is a real technical reason
- the reason is documented
- the exception does not silently weaken the overall security model

Examples:
- a service requires separate auth callback router
- a service requires additional router rules for a documented path
- a service intentionally exposes a non-HTTP port outside Traefik

---

## Definition of done

A routing change is complete when:

- the service class is correct
- the hostname is correct
- the labels are on the correct service
- the route works through the intended entrypoint
- required middleware loads successfully
- no unintended exposure was introduced
