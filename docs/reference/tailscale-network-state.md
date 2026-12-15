# Tailscale And Tailnet Network State

## Purpose

Use this reference when continuing work on Tailscale, tailnet ingress, or the
network boundary between Ubuntu WSL2, Docker Desktop, Traefik, and Cloudflare.

Checked-in Compose and policy files remain the source of truth. Verify
host/runtime state with the commands below instead of assuming it from this
document.

---

## Architecture

* Tailscale runs on the Ubuntu 24.04 WSL2 host, not in the `gateway` Compose
  project.
* Tailscale node hostname: `docker`.
* MagicDNS HTTPS hostname: `docker.liger-lydian.ts.net`.
* Tailscale Serve terminates TLS with a Tailscale-managed certificate and
  forwards all paths to `http://127.0.0.1:8080`.
* Traefik runs under Docker Desktop, publishes host ports `80` and `443`, and
  publishes `8080` only on `127.0.0.1`.
* Traefik joins the external `proxy` network with alias `gateway_traefik`;
  `cloudflared` continues to target `https://gateway_traefik:443`.
* Existing Cloudflare DNS-01 certificates and Cloudflare Tunnel/LAN routes
  remain unchanged.

Tailnet traffic path:

```text
Tailscale client
-> MagicDNS: docker.liger-lydian.ts.net
-> Ubuntu host Tailscale Serve :443 (TLS termination)
-> Traefik tailscale entrypoint 127.0.0.1:8080 (HTTP)
-> target service
```

The previous `tail4ff9ed.ts.net` domain is obsolete.

---

## Source Of Truth

* `shared/.env.global`: `TAILSCALE_HOSTNAME=docker`, `TAILSCALE_DOMAIN=liger-lydian.ts.net`
* `gateway/compose.yml`: Traefik entrypoints, port publishing, and proxy alias
* `apps/jellyfin/compose.yml`: current tailnet router example
* `docs/policies/routing-contract.md`: tailnet routing requirements
* `apps/jellyfin/README.md`: Jellyfin base-path and LAN behavior
* `docs/reference/known-exceptions.md`: Jellyfin and gateway exceptions

---

## Current Tailnet Service

Jellyfin is the only service currently exposed through the shared tailnet
hostname:

* URL: `https://docker.liger-lydian.ts.net/jellyfin`
* Router: `Host(docker.liger-lydian.ts.net) && PathPrefix(/jellyfin)`
* Entrypoint: `tailscale` (HTTP-only)
* No `tls=true`, no `certresolver`, and no `StripPrefix`
* Jellyfin server `BaseUrl`: `/jellyfin`
* `JELLYFIN_PublishedServerUrl`: `https://docker.liger-lydian.ts.net/jellyfin`
* No Authentik on the tailnet route; Jellyfin authentication and Tailscale ACLs apply
* LAN route: `https://jellyfin.int.timopoly.com/jellyfin` behind Authentik; its
  root redirects to `/jellyfin`

---

## Host State To Verify

These host-level pieces were configured during the migration. Verify them
rather than assuming they survived a reboot:

```bash
tailscale status
tailscale ip -4
tailscale serve status
ls -l /dev/net/tun
```

Expected:

* `docker` is online in the tailnet. Do not hardcode its assigned IP.
* `/dev/net/tun` is a character device with major/minor `10, 200`.
* `tailscale serve status` shows `https://docker.liger-lydian.ts.net` forwarding
  `/` to `http://127.0.0.1:8080`.

Host configuration used:

* `/etc/tmpfiles.d/tailscale-tun.conf` persists `/dev/net/tun`:

  ```text
  d /dev/net 0755 root root -
  c /dev/net/tun 0600 root root - 10:200
  ```

* Join command: `sudo tailscale up --hostname=docker --accept-dns=false`
* Tailscale SSH: `sudo tailscale set --ssh`; the current ACL permits a user to
  access their own devices in check mode.
* Serve command: `sudo tailscale serve --bg --https=443 http://127.0.0.1:8080`
* Windows Task Scheduler task: `Start Ubuntu WSL for Tailscale`
  * Trigger: at logon, 30-second delay
  * Action: `C:\Windows\System32\wsl.exe -d Ubuntu --exec /usr/bin/systemctl start tailscaled`
  * Verify after the next Windows reboot.

---

## Adding A New Tailnet Service

Add the service to `proxy` and route it through the existing `tailscale`
entrypoint:

```yaml
labels:
  - traefik.enable=true
  - traefik.docker.network=proxy
  - traefik.http.routers.myapp-tailscale.rule=Host(`${TAILSCALE_HOSTNAME}.${TAILSCALE_DOMAIN}`) && PathPrefix(`/myapp`)
  - traefik.http.routers.myapp-tailscale.entrypoints=tailscale
  - traefik.http.routers.myapp-tailscale.service=myapp
  - traefik.http.services.myapp.loadbalancer.server.port=8080
```

Requirements:

* Do not add TLS or certificate-resolver labels to the tailnet router.
* Do not strip the prefix. Configure the application to use `/myapp` as its
  base path.
* The application must support subpath hosting. Root-only applications cannot
  share this hostname.
* Add the shared hostname to the stack's `service.meta.json`; tailnet-only
  entries do not appear in the landing catalog unless they are also present in
  Cloudflare Tunnel ingress.
* Use the shared Authentik middleware unless omission is explicitly documented
  as a known exception and relies on Tailscale ACLs plus application
  authentication.

---

## Critical Constraints

* Docker Desktop runs containers outside the Ubuntu WSL2 network namespace. Do
  not bind Traefik to the host's Tailscale IP.
* A curl from the Ubuntu host to `https://docker.liger-lydian.ts.net` can hit
  Docker Desktop's wildcard 443 listener and return Traefik's default
  certificate/404. Test from another tailnet peer, such as Windows `curl.exe`.
* All tailnet services share one MagicDNS hostname and one Tailscale-managed
  certificate; path allocation must remain unambiguous.
* Do not remove the `gateway_traefik` alias from Traefik; `cloudflared` depends
  on it.

---

## Migration Cleanup Completed

* Removed the containerized `gateway_tailscale` service and
  `gateway_tailscale-state` volume.
* Deleted `gateway/tailscale/serve.json`.
* Removed the obsolete `jellyfin.tailscale.timopoly.com` Cloudflare DNS-only
  record.
* Deleted the old `jellyfin-tailscale` tailnet node.
* Removed the unused `TAILSCALE_AUTHKEY` from `shared/.env.secrets`.
