# Kopia

For the current deployment state and next tasks, see
[Kopia Family Backup Handoff](../../docs/reference/kopia-family-backup-handoff.md).

## Purpose

This stack provides a private Kopia repository server for each family member.
Each repository has its own persistent storage, Kopia configuration, TLS
certificate, credentials, and dedicated Tailscale node.

Family members install KopiaUI or the Kopia CLI on their own computers and
connect directly to their assigned repository server through a Tailscale node
share. Kopia performs scheduling, snapshot browsing, retention, and restore on
the family computer.

---

## Stack Class

Internal-only service with a documented tailnet-sharing ingress exception.

There is no public or LAN route, no Traefik route, no Authentik middleware, no
Cloudflare dependency, and no published host port.

---

## Services

| Service | Tailscale node | Repository |
| :--- | :--- | :--- |
| `kopia-tim` | `kopia-tim.${TAILSCALE_DOMAIN}` | `${KOPIA_STORAGE_ROOT}/tim` |
| `kopia-tim-tailscale` | `kopia-tim` | Tailscale sidecar for Tim |
| `kopia-katharina` | `kopia-katharina.${TAILSCALE_DOMAIN}` | `${KOPIA_STORAGE_ROOT}/katharina` |
| `kopia-katharina-tailscale` | `kopia-katharina` | Tailscale sidecar for Katharina |

Each Kopia container is attached only to a private Docker network shared with
its corresponding Tailscale sidecar. The Tailscale sidecar is userspace-only,
publishes no host port, and forwards tailnet TCP port `443` to Kopia's internal
TLS/gRPC port `51515`.

The Tailscale TCP forward preserves Kopia's TLS connection end-to-end. TLS is
not terminated by Tailscale or Traefik.

---

## Storage

Repository storage is outside the stack directory:

```text
${KOPIA_STORAGE_ROOT}/tim
${KOPIA_STORAGE_ROOT}/katharina
```

Runtime configuration, cache, logs, and TLS certificates remain under ignored
stack data directories:

```text
apps/kopia/data/tim/
apps/kopia/data/katharina/
```

The repository directories are the backup data and therefore are not included
by `stack backup`. `/mnt/d/Docker/kopia` is a single local copy; protect it with
a separate disk, NAS, or offsite copy.

The Kopia repository encryption passwords are held by the server. Family
members authenticate with individual Kopia server user accounts and do not
receive the repository encryption password.

---

## Required Secrets

Add these entries to `shared/.env.secrets`:

```dotenv
KOPIA_TAILSCALE_AUTHKEY=tskey-auth-...
KOPIA_TIM_REPO_PASSWORD=<unique strong password>
KOPIA_KATHARINA_REPO_PASSWORD=<unique strong password>
```

`KOPIA_TAILSCALE_AUTHKEY` must be a reusable, non-ephemeral Tailscale auth key
tagged `tag:kopia`. It creates both dedicated sidecar nodes.

Keep the repository passwords in the operator password manager. They are
needed to recover or inspect the repository directly and are not family-member
login credentials.

---

## Tailscale Setup

The Kopia nodes are shared individually with family members. Family members do
not join the server tailnet.

### 1. Define the tag

Add `tag:kopia` to `tagOwners` in the server tailnet policy. Replace the email
address with the tailnet owner/admin account:

```json
"tagOwners": {
  "tag:kopia": ["<tailnet-owner@example.com>"]
}
```

### 2. Restrict shared-user access

Add a grant allowing shared users to reach only TCP port `443` on Kopia nodes.
Merge this with the existing policy:

```json
"grants": [
  {
    "src": ["autogroup:shared"],
    "dst": ["tag:kopia"],
    "ip": ["tcp:443"]
  }
]
```

Tailscale treats `"src": ["*"]` as including shared users, and grants are
additive. If the policy already has a broad grant like
`{"src":["*"],"dst":["*"],"ip":["*"]}`, narrow its source to selectors for the
server's own tailnet devices, such as
`["autogroup:member", "tag:docker-services", "tag:docker-service"]`, before
adding the shared-user Kopia grant. Adding a narrower grant does not override
an existing broad grant.

The node itself forwards only that port to Kopia.

### 3. Create the auth key

In the Tailscale admin console, create a reusable, non-ephemeral auth key
tagged `tag:kopia`, then place it in `shared/.env.secrets` as
`KOPIA_TAILSCALE_AUTHKEY`.

An existing key with a different tag will not produce `tag:kopia` nodes.

### 4. Start the stack

```bash
stack up kopia
stack ps kopia
```

The server tailnet should show two new machines:

```text
kopia-tim
kopia-katharina
```

### 5. Share the nodes

In the Tailscale admin console:

1. Share `kopia-tim` with Tim's Tailscale user account.
2. Share `kopia-katharina` with Katharina's Tailscale user account.
3. Have each recipient accept the node share in their own tailnet.

Do not share both nodes with both people. Do not share the `gateway_tailscale`,
`docker`, or any other homelab node.

Node shares are accepted by user accounts. Do not use tagged recipient devices
for access to a shared node.

After acceptance, the full MagicDNS name remains in the server tailnet
namespace:

```text
https://kopia-tim.<server-tailnet>.ts.net:443
https://kopia-katharina.<server-tailnet>.ts.net:443
```

The server tailnet's grants restrict shared users to TCP port `443`.

---

## Kopia Initialization

On first start, each container initializes an independent filesystem
repository, enables Kopia ACLs, and generates a self-signed TLS certificate.
Each server runs only the gRPC repository service; its HTML UI and control API
are disabled.

The TLS certificate persists in `apps/kopia/data/<member>/tls/`. Kopia prints
the certificate SHA-256 fingerprint during first startup:

```bash
stack logs kopia
```

Look for:

```text
SERVER CERT SHA256: <fingerprint>
```

Later starts print the same value as:

```text
KOPIA SERVER CERT SHA256: <fingerprint>
```

Do not distribute one member's fingerprint or login credentials to another
member.

---

## Add a Family Device Account

Kopia identifies a client as `<lowercase-user>@<lowercase-hostname>`. Add one
Kopia server user for each computer that will connect to that member's
repository.

For example, for Tim's laptop identity `tim@tim-laptop`:

```bash
docker exec -it kopia_kopia_tim \
  kopia server users add --ask-password tim@tim-laptop
stack restart kopia
```

For Katharina:

```bash
docker exec -it kopia_kopia_katharina \
  kopia server users add --ask-password katharina@katharina-laptop
stack restart kopia
```

Adding a user is an administrative action against the repository, not a direct
change to a running container configuration.

Use one account per device so a lost computer can be revoked independently:

```bash
docker exec -it kopia_kopia_tim \
  kopia server users delete tim@tim-laptop
stack restart kopia
```

The repository ACL allows the authenticated devices of one member to read all
snapshots and policies in that member's repository. Members never receive
credentials for the other member's repository.

---

## Connect a Family Computer

Install Tailscale and KopiaUI or the Kopia CLI on the family computer.

For Tim, use:

- Repository server URL: `https://kopia-tim.<server-tailnet>.ts.net:443`
- Server certificate SHA-256: Tim's value from the Kopia logs
- Kopia server account: the per-device identity registered above
- Password: the password chosen with `kopia server users add`

Kopia's certificate fingerprint is used for trust. The TLS certificate is not
issued by a public CA.

For CLI connections, the explicit equivalent is:

```bash
kopia repository connect server \
  --url="https://kopia-tim.<server-tailnet>.ts.net:443" \
  --server-cert-fingerprint="<tim-server-fingerprint>" \
  --override-username="tim" \
  --override-hostname="tim-laptop"
```

The server identity must match the account added on the Kopia server. Schedule
backups, retention, browsing, and restore locally in KopiaUI or Kopia CLI.

---

## Operations

Deploy or update:

```bash
stack up kopia
```

Show status:

```bash
stack ps kopia
```

View logs:

```bash
stack logs kopia
```

Restart after adding, changing, or revoking a Kopia server user:

```bash
stack restart kopia
```

Validate:

```bash
stack validate kopia
```

---

## Security and Reliability Notes

- There are no published container ports.
- Each Tailscale sidecar and Kopia server share only that member's private
  Docker network.
- `tag:kopia` nodes are silent except for the single Tailscale TCP forward.
- Tailscale node sharing supplies network access, not Kopia authentication.
- Each member has an independent repository, encryption password, and users.
- Kopia's server operator can decrypt the repositories because the repository
  passwords are configured on the server.
- A local repository copy protects against client-device loss, not server disk
  failure. Maintain a second copy in a separate failure domain.
