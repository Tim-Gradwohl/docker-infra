# Kopia Family Backup Handoff

Last verified: 2026-12-24 (Europe/Berlin)

Use this document to resume work on the family Kopia backup service. It records
the current non-secret state and outstanding tasks. Never copy values from
`shared/.env.secrets`, repository data, Docker volumes, or live logs into Git.

## Scope And Decisions

- Private family backup service for two members: `tim` and `katharina`.
- Central server runs on the existing Docker/WSL2 host.
- Each member has an independent Kopia repository server and repository:
  - `/mnt/d/Docker/kopia/tim`
  - `/mnt/d/Docker/kopia/katharina`
- Kopia repository-server mode keeps repository data encrypted at rest.
  Repository encryption passwords are held by the server in
  `shared/.env.secrets`; family members receive separate per-device Kopia user
  passwords.
- Connectivity is Tailscale-only. There is no Cloudflare, Authentik, Traefik
  route, SFTPGo, or published container port for this stack.
- Each member has one dedicated Tailscale node. Tailnet TCP/443 is forwarded
  unchanged to the member's internal Kopia TLS/gRPC port `51515`.
- Tim currently uses `Tims-PC`, which is a direct member of the server tailnet.
  Katharina is expected to access from her own tailnet through a Tailscale
  node share.
- Kopia encryption cannot be disabled.

## Implemented Stack

Primary files:

- `apps/kopia/compose.yml`
- `apps/kopia/.env`
- `apps/kopia/scripts/start-kopia.sh`
- `apps/kopia/tailscale/tim.json`
- `apps/kopia/tailscale/katharina.json`
- `apps/kopia/README.md`

Repo integration:

- `bin/stack` loads `shared/.env.secrets` for the `kopia` stack.
- `docs/reference/known-exceptions.md` documents the tailnet-only L4 ingress.
- `docs/reference/tailscale-network-state.md` documents the dedicated nodes.
- `CHANGELOG.md` contains the 3.9.88 Kopia stack entry.

Images:

- `kopia/kopia:0.23.1`
- `tailscale/tailscale:v1.106.6`

## Verified Runtime State

Verified on the date above:

- All four containers are running and healthy:
  - `kopia_kopia_tim`
  - `kopia_tailscale_tim`
  - `kopia_kopia_katharina`
  - `kopia_tailscale_katharina`
- Both Tailscale sidecars are in `Running` state with no reported health errors.
- Both Tailscale nodes carry `tag:kopia`:
  - `kopia-tim.liger-lydian.ts.net`
  - `kopia-katharina.liger-lydian.ts.net`
- Both sidecars forward `tcp:443` to their own Kopia service on `:51515`.
- Both Kopia repositories initialized successfully and are encrypted.
- `shared/.env.secrets` contains:
  - `KOPIA_TAILSCALE_AUTHKEY`
  - `KOPIA_TIM_REPO_PASSWORD`
  - `KOPIA_KATHARINA_REPO_PASSWORD`
- Tim's Kopia repository has one registered device account:
  - `tim@tims-pc`
- Tim completed a snapshot and restored it to a separate test directory
  successfully.
- Katharina's Kopia repository has no registered device accounts yet.
- `Tims-PC` is currently online and is a direct, untagged member of the server
  tailnet. Tim therefore does not need a node share while that remains true.

Public server certificate fingerprints:

```text
Tim:
E1F8BB225BB37279DD8569BDD2CA2E131F79B7FABC588C9D9F63458768A5C10A

Katharina:
642612834631123E44775345A4B0A56B9EE899A31989997FFF1F59CB23F557F1
```

The fingerprints are persisted in ignored runtime files under
`apps/kopia/data/<member>/config/server-cert.sha256`. They remain valid while
the generated TLS files under `apps/kopia/data/<member>/tls/` are retained.

## Git State

The work is not yet durable outside this working tree:

- Branch: `main`, tracking `origin/main`
- Last committed HEAD: `ad5f99a Route Tailscale Services through gateway sidecar`
- `apps/kopia/` is untracked.
- The related tracked file changes are uncommitted.

The repository has an `origin` remote. Commit and push after the remaining
non-secret handoff state is reviewed if the change should be available from
another machine.

## External State Not Stored In Git

The following are runtime or control-plane state and must be inspected rather
than assumed:

- Kopia user accounts and password hashes live in each encrypted repository.
- Repository passwords and the Tailscale auth key live in
  `shared/.env.secrets`.
- Generated Kopia TLS certificates, configs, logs, and caches live under
  ignored `apps/kopia/data/`.
- Tailscale node state lives in Docker named volumes.
- Tailscale ACLs, node sharing, and accepted invitations live in the Tailscale
  admin console.
- Family-member Kopia UI passwords are held by the user, not in this repository.

## Tailscale Policy Expectation

The server tailnet policy should contain `tag:kopia` ownership and restrict
shared users to TCP/443 on Kopia nodes.

The expected shared-user grant is:

```json
{
  "src": ["autogroup:shared"],
  "dst": ["tag:kopia"],
  "ip": ["tcp:443"]
}
```

The policy should not leave a broad `src: ["*"]` grant that also applies to
shared users. Grants are additive; a narrower grant does not override a broad
one. The existing broad grant was expected to be narrowed to selectors for the
server's own tailnet devices, such as:

```json
["autogroup:member", "tag:docker-services", "tag:docker-service"]
```

Status: **UNVERIFIED** in the Tailscale admin console as of the last check.

## Next Tasks

### 1. Finish Katharina's Setup

- Confirm the Tailscale policy contains `tag:kopia` and the restrictive
  `autogroup:shared` grant.
- Share only `kopia-katharina` with Katharina's Tailscale user account.
- Have Katharina accept the share from her own tailnet.
- Determine her computer's exact Kopia identity, normally lowercase
  `<os-user>@<hostname>`.
- Add one Kopia user per computer:

  ```bash
  docker exec -it kopia_kopia_katharina \
    kopia server users add --ask-password katharina@<hostname>
  stack restart kopia
  ```

- Install KopiaUI `0.23.1` on her computer.
- Connect using:

  ```text
  URL:         https://kopia-katharina.liger-lydian.ts.net:443
  Fingerprint: 642612834631123E44775345A4B0A56B9EE899A31989997FFF1F59CB23F557F1
  ```

- Complete a small snapshot and restore test to a separate directory before
  adding her main folders.

### 2. Finish Tim's Configuration

- Verify which folders Tim configured as snapshot sources.
- Add remaining user folders as separate sources.
- Avoid `AppData`, `C:\Windows`, `C:\Program Files`, and backing up all of
  `C:\` by default.
- Confirm the schedule, run-missed behavior, retention policy, and KopiaUI
  launch-at-login/tray behavior.

### 3. Decide Tim's Network Model

`Tims-PC` is currently a direct server-tailnet member and therefore receives
the normal member access policy. If Tim should have the same restricted model
as Katharina, move `Tims-PC` into Tim's own tailnet and share `kopia-tim` with
Tim instead.

Do not share `kopia-tim` to the server tailnet; the node is already present
there.

### 4. Add A Second Backup Copy

`/mnt/d/Docker/kopia` is currently a single local copy. Disk or host failure
would destroy both repositories. Plan a second copy on another disk, NAS, or
offsite target and document the restore procedure for that copy.

### 5. Commit And Push

After reviewing the non-secret changes:

```bash
git add apps/kopia .gitignore CHANGELOG.md bin/stack \
  docs/reference/known-exceptions.md \
  docs/reference/tailscale-network-state.md \
  docs/reference/kopia-family-backup-handoff.md
git commit -m "Add Kopia family backup stack"
git push origin main
```

Do not add `shared/.env.secrets`, `apps/kopia/data/`, `/mnt/d/Docker/kopia`,
certificate private keys, password hashes, or Docker volumes.

## Useful Verification Commands

```bash
cd /home/tim/stacks

git status --short --branch
stack ps kopia
stack validate kopia

for member in tim katharina; do
  printf '%s: ' "$member"
  cat "apps/kopia/data/$member/config/server-cert.sha256"
done

docker exec kopia_kopia_tim kopia server users list
docker exec kopia_kopia_katharina kopia server users list

docker exec kopia_tailscale_tim tailscale status --json | \
  jq '{state:.BackendState,self:{hostname:.Self.HostName,dns:.Self.DNSName,tags:.Self.Tags},health:.Health}'

docker exec kopia_tailscale_katharina tailscale status --json | \
  jq '{state:.BackendState,self:{hostname:.Self.HostName,dns:.Self.DNSName,tags:.Self.Tags},health:.Health}'
```

The Kopia client URL must include the explicit `:443` port. Omitting it causes
Kopia's gRPC resolver to fail with a missing-port target error.

## Open Questions / UNVERIFIED

- Whether the corrected Tailscale policy is saved in the admin console.
- Whether Katharina has accepted a share for `kopia-katharina`.
- Whether Tim added additional folder sources and schedules beyond the first
  tested snapshot.
- Whether Tim should remain in the server tailnet or move to his own tailnet.
- What second-copy storage target will be used for `/mnt/d/Docker/kopia`.
