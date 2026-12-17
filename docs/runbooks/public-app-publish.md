# Public App Publish Runbook

This runbook defines the **standard procedure to publish a new public app** in this repository.

It follows:
- `AGENTS.md` (policy & constraints)
- `docs/policies/compose-contract.md` (Compose contract)
- `docs/checklists/new-stack.md` (new stack creation checklist)

---

## Purpose

Use this runbook when:

- adding a new internet-facing service
- exposing an existing LAN/internal service publicly
- fixing a broken public route

---

## Definition of a Public App

A public app is reachable via:

Cloudflare → Tunnel → Traefik → Authentik (unless a documented exemption applies) → Service

It must:
- be reachable via public DNS
- be routed through Traefik
- use HTTPS
- use the shared auth middleware unless an exemption is documented in the stack README
- include the default local (`int`) and tailnet routes unless a documented exception applies

Default access paths for new public apps:

- public: `https://<APP_HOST>.<PUBLIC_DOMAIN>`
- local: `https://<APP_HOST>.<LOCAL_DOMAIN>`
- tailnet Service: `https://<APP_HOST>.<TAILSCALE_DOMAIN>/`

---

## Preconditions

Before starting, verify:

- domain exists in Cloudflare
- tunnel is configured and running (`cloudflared`)
- Traefik is running and connected to `proxy`
- Authentik is operational (unless the stack has a documented auth exemption)

If any of these are missing → STOP and fix infrastructure first.

---

## Step 1 — Create Stack

Create new directory:

```
apps/<app-name>/
```

Add:
- `compose.yml`
- `.env` (if needed)
- `README.md`
- `service.meta.json` (required app catalog metadata)

Use the **Public + local + tailnet web app template** from `docs/policies/compose-contract.md`.

`service.meta.json` records metadata for public and local hostnames only. The
Tailscale Service hostname is excluded from per-app metadata because it is not
a Cloudflare/landing catalog entry. The landing catalog only publishes public
hostnames present in Cloudflare tunnel ingress; a local-only entry does not
make an app appear on landing.

Create or fill the file after the Compose file is ready:

```bash
stack meta <stack>
```

Review the generated placeholder fields before validating the stack.

---

## Step 2 — Configure Environment

Define required variables:

```
APP_ID=<app_id>
APP_HOST=<subdomain>
```

Ensure global values exist:

- `PUBLIC_DOMAIN`
- `LOCAL_DOMAIN`
- `TAILSCALE_DOMAIN`
- `TRAEFIK_AUTH_MIDDLEWARE`
- `TRAEFIK_CERTRESOLVER`

Do NOT hardcode secrets.

---

## Step 3 — Configure Traefik Routing

Verify labels on routed service:

- `traefik.enable=true`
- `traefik.docker.network=proxy`
- public `Host()` rule using `PUBLIC_DOMAIN`
- local `Host()` rule using `LOCAL_DOMAIN`
- tailnet `Host()` rule using the dedicated Service hostname `${APP_HOST}.${TAILSCALE_DOMAIN}` at root
- separate public, local, and tailnet router names
- public and local routers use `entrypoints=websecure`, `tls=true`, and the correct certresolver
- tailnet router uses `entrypoints=tailscale` with no `tls=true` or certresolver
- shared auth middleware on all routes (unless a documented exemption applies)
- all three routers target the shared `${APP_ID}` service
- no `PathPrefix`, `StripPrefix`, or application base-path change is used
- the Tailscale Service is defined in `gateway/tailscale/serve.json` and the tagged `gateway_tailscale` host advertisement is approved

Ensure:
- service is attached to `proxy`
- no direct `ports:` exposure

---

## Step 4 — Deploy Stack

```
stack up <app>
```

Verify:
- containers start
- no immediate crashes

---

## Step 5 — Verify Container State

```
stack ps <app>
```

Check:
- all services are running
- no restart loops

---

## Step 6 — Verify Networking

Ensure routed container:

- is attached to `proxy`
- is attached to `internal` if needed

---

## Step 7 — Verify Traefik Routing

Check:

- route appears in Traefik dashboard/logs
- no middleware errors
- correct service port is used

Common issues:
- wrong network
- wrong label names
- missing middleware

---

## Step 8 — Verify DNS and Tunnel

Check:

- DNS record exists in Cloudflare
- tunnel routes hostname to Traefik

If DNS works but service does not:
→ problem is inside Docker / Traefik

Tailnet routes do not use Cloudflare DNS, Cloudflare Tunnel ingress, or a
Cloudflare certificate. They resolve through per-service MagicDNS names and are
served by Tailscale Services hosted by `gateway_tailscale`.

---

## Step 9 — Verify Access

Open:

```
https://<APP_HOST>.<PUBLIC_DOMAIN>
https://<APP_HOST>.<LOCAL_DOMAIN>
https://<APP_HOST>.<TAILSCALE_DOMAIN>/
```

Test the tailnet URL from another tailnet peer, not from the Ubuntu host itself;
Docker Desktop's wildcard port 443 listener can intercept local-host probes.

Check:

- HTTPS works
- certificate is valid
- page loads

If protected:

- Authentik login appears
- login succeeds
- redirect works

---

## Step 10 — Validate Security

Confirm:

- no unintended ports exposed
- service not publicly reachable outside Traefik
- shared auth middleware applied (unless a documented exemption applies)
- tailnet route has no Cloudflare DNS/certificate dependency and remains tailnet-only

---

## Step 11 — Documentation

Update:

- `apps/<app>/README.md`
- `apps/<app>/service.meta.json`
- any relevant docs

Document:
- stack class
- purpose
- required environment variables
- exposed public, local, and tailnet URLs
- internal ports
- volumes
- dependencies
- special requirements
- exceptions to policy

---

## Troubleshooting

### 404 from Traefik

Check:
- container running
- container on `proxy`
- labels correct

---

### Auth loop / failure

Check:
- HTTPS enforced
- middleware correct
- Authentik reachable

---

### Service unreachable

Check:
- container logs
- internal port matches label
- service actually listening

---

### Works locally but not externally

Check:
- DNS
- Cloudflare tunnel
- hostname mismatch

---

## Rollback

If deployment breaks:

```
stack down <app>
```

Revert changes in Git.

---

## Definition of Done

A public app is complete when:

- reachable via HTTPS
- correctly routed via Traefik
- public and local hostnames resolve and load
- the tailnet URL resolves and loads from a tailnet client
- auth works (unless a documented exemption applies)
- no direct port exposure
- follows compose contract
- `service.meta.json` exists and is keyed by every exact public and local routed hostname
- public, local (`int`), and tailnet routes are all defined by default
- documentation is updated

---

## Notes

- Do not bypass Traefik
- Do not expose services directly
- Do not skip validation steps
