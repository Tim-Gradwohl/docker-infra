# Gitea

## Purpose

This stack runs the Gitea web application for Git over HTTP(S).

Operator note provided in-session:

* Gitea is the main private source of truth
* changes are pushed to private Gitea first
* the private Gitea then mirrors to the public GitHub repository

The routing and runtime details below are based on the checked-in `compose.yml`.

---

## Stack Class

Public app.

Reason:

* the stack is routed through Traefik
* the router rules cover public, local, and Tailscale Service hostnames
* the routed service joins the external `proxy` network
* the route uses `websecure` with TLS enabled

---

## Main Service

Service:

* `gitea`

Image:

* `gitea/gitea:latest`

Restart policy:

* `unless-stopped`

Container name:

* `gitea`

---

## Routing

Routed service:

* `gitea`

Router rules:

* public: `Host(\`gitea.${PUBLIC_DOMAIN}\`)`
* local: `Host(\`gitea.${LOCAL_DOMAIN}\`)`
* tailnet: `Host(\`gitea.${TAILSCALE_DOMAIN}\`)` on the HTTP-only `tailscale` entrypoint

Entrypoint:

* `websecure` for public/local routes
* `tailscale` (HTTP-only) for the tailnet Service route

TLS:

* enabled on `websecure`
* certresolver: `cloudflare`
* TLS for the tailnet route terminates at the Tailscale Service

Traefik service target:

* service name: `gitea`
* container port: `3000`

No direct host HTTP port is published in this stack.

---

## Middleware

Gitea routes do not use `${TRAEFIK_AUTH_MIDDLEWARE}` because HTTP(S) Git clients must authenticate directly against Gitea. ForwardAuth in front of the whole route would break non-interactive `git clone` and `git push` operations.

---

## Environment

The checked-in Compose file sets:

* `USER_UID=1000`
* `USER_GID=1000`
* `GITEA__server__DOMAIN=gitea.${PUBLIC_DOMAIN}`
* `GITEA__server__ROOT_URL=http://gitea.${PUBLIC_DOMAIN}/`
* `GITEA__server__HTTP_PORT=3000`
* `GITEA__server__START_SSH_SERVER=false`

Variables referenced from repo/global context:

* `PUBLIC_DOMAIN`
* `LOCAL_DOMAIN`

Notes from checked-in config:

* SSH server is disabled
* the stack is configured for HTTP(S) Git only
* registration hardening is present only as a commented optional setting

---

## Storage

Volumes:

* named volume `gitea_data` mounted at `/data`
* `/etc/timezone:/etc/timezone:ro`
* `/etc/localtime:/etc/localtime:ro`

---

## Networks

Attached networks:

* external `proxy`

This stack does not define an internal network in the checked-in Compose file.

---

## Dependencies

No `depends_on` relationships are declared in the checked-in Compose file.

Infrastructure dependencies implied by routing:

* Traefik / gateway for HTTP(S) routing
* the external `proxy` Docker network

---

## Exposure Summary

Confirmed from the checked-in Compose file:

* public Traefik route on `gitea.${PUBLIC_DOMAIN}`
* local Traefik route on `gitea.${LOCAL_DOMAIN}`
* tailnet Service route on `gitea.${TAILSCALE_DOMAIN}`
* HTTPS/TLS enabled on `websecure`
* no direct host HTTP port exposure
* Gitea-managed authentication on all three routes

---

## Operations

Deploy or update:

```bash
stack up gitea
```

Logs:

```bash
stack logs gitea
```

Container status:

```bash
stack ps gitea
```

---

## Unverified

The following are not documented here because they are not proven by the checked-in `compose.yml` alone:

* repository mirroring configuration details inside Gitea
* user, org, and permission model
* webhook behavior
* backup procedure
* whether the configured `ROOT_URL` is intentionally HTTP behind Traefik or should be changed
