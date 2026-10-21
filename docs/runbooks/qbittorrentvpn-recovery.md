# qBittorrentVPN Recovery

## Symptoms

* gluetun unhealthy
* DNS failures
* ping 1.1.1.1 fails
* WireGuard shows connected but no traffic

## Root cause

* stale wg0.conf

---

## Manual fix

stk down qbittorrentvpn
rm wireguard-pia/wg0.conf
regenerate config
stk up qbittorrentvpn

Validate:

docker exec qbittorrentvpn_gluetun ping -c1 1.1.1.1

---

## Automated fix

* qb-vpn-refresh
* qb-vpn-watchdog

Detection:

* unhealthy container
* log pattern
* failed connectivity


---
## Incident 2026-10-21: missing wg0.conf and mount shadow

### Symptoms

- Gluetun stuck in created or exited state
- qBittorrent cannot join the Gluetun network namespace
- Mount error for /gluetun/wireguard/wg0.conf

### Root cause

- wireguard-pia/wg0.conf was deleted and empty
- Docker created gluetun/wireguard/wg0.conf as an empty directory, shadowing the file mount
- pia-pf regenerated a different tunnel after restart, so its forwarded port no longer belonged to the Gluetun tunnel

### Fix used

1. Verify pia-pf has a nonempty /etc/wireguard/wg0.conf
2. Copy it to the host shared path and protect it:
    docker exec qbittorrentvpn_pia-pf cp /etc/wireguard/wg0.conf /pia-shared/wg0.conf
    docker exec qbittorrentvpn_pia-pf chown 1000:1000 /pia-shared/wg0.conf
    docker exec qbittorrentvpn_pia-pf chmod 600 /pia-shared/wg0.conf
3. Remove only the empty shadow directory:
    docker exec qbittorrentvpn_pf-writer rmdir /gluetun/wireguard/wg0.conf
4. Recreate only Gluetun and qBittorrent. Avoid recreating pia-pf:
    stack up qbittorrentvpn --no-deps --force-recreate gluetun qbittorrent

### Validation

    stack ps qbittorrentvpn
    docker exec qbittorrentvpn_gluetun ping -c1 1.1.1.1
    docker exec qbittorrentvpn_gluetun wget -qS -O /dev/null http://127.0.0.1:8080/
    docker exec qbittorrentvpn_pia-pf cmp /etc/wireguard/wg0.conf /pia-shared/wg0.conf
    docker exec qbittorrentvpn_port-sync cat /gluetun/forwarded_port

Wait up to 30 seconds for port-sync, then compare the forwarded port with the qBittorrent Session Port.

Result on 2026-10-21: all five containers running, Gluetun and pia-pf healthy, VPN ping succeeded, qBittorrent returned HTTP 200, and the forwarded port and qBittorrent port were both 36357.

### Future-agent warning

pia-pf regenerates /etc/wireguard/wg0.conf on every container start. Gluetun uses the static host copy at wireguard-pia/wg0.conf, so endpoints can diverge after any pia-pf restart. Re-run the alignment, then recreate only Gluetun and qBittorrent. The durable fix is one shared tunnel for downloads and port forwarding.
