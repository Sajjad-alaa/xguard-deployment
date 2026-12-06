 <p align="center">
    <img src="docs/header.png" alt="xguard">
 </p>

# XGuard deployment

Ways to run [XGuard](https://github.com/Sajjad-alaa/xguard-core), an AGPL-3.0 fork of Defguard
2.2: Core (web UI, API, identity), Edge (public enrollment portal and client API, image
`xguard-proxy`) and Gateway (WireGuard).

| Path | What it is | Status |
|---|---|---|
| [`docker-compose2.0/`](docker-compose2.0) | Core, Edge, Gateway and PostgreSQL on one host, with automatic adoption | **maintained**, see [docs/compose.md](docs/compose.md) |
| [`docker-compose2.0/setup.sh`](docker-compose2.0/setup.sh) | one-line installer for that stack (generates the secrets) | **maintained** |
| [`2.x/docker-compose/segmented/`](2.x/docker-compose/segmented) | Core, Edge and Gateway on separate hosts, adopted in the wizard | maintained |
| [`charts/`](charts) | Helm charts `xguard` (Core and PostgreSQL, optional Edge and Gateway), `xguard-proxy`, `xguard-gateway` | maintained, see [docs/kubernetes.md](docs/kubernetes.md) |
| `docker-compose2.0/docker-compose.{firewall,ha,ldap}.yaml` | development and test scenarios with fixed passwords | test only |
| `terraform2.0/`, `cloudformation/`, `ova/` | AWS and VM images inherited from Defguard | **not working yet**: they install packages from an apt repository (`apt.xguard.local` placeholder) that XGuard does not publish, or build on Defguard's CI |
| `index.yaml` | Helm repository index inherited from Defguard | stale; no XGuard chart repository is published yet |

The Defguard 1.x layouts (`docker-compose/`, `docker-compose-segmented/`, `gateway/`,
`terraform/`) were removed; they remain in the git history. Inherited CI workflows that need
Defguard's self-hosted runners are parked in `.github/inherited-workflows/`; the active one is
`.github/workflows/lint.yml`.

## Quick start (docker compose)

On a Linux host with Docker and the compose plugin:

```bash
bash <(curl -sSL https://raw.githubusercontent.com/Sajjad-alaa/xguard-deployment/HEAD/docker-compose2.0/setup.sh)
```

or by hand:

```bash
git clone https://github.com/Sajjad-alaa/xguard-deployment && cd xguard-deployment/docker-compose2.0
cp .env.example .env && chmod 600 .env
# set XGUARD_DB_PASSWORD, XGUARD_EDGE_ADOPTION_TOKEN and XGUARD_GATEWAY_ADOPTION_TOKEN
# (each one: openssl rand -hex 32)
docker compose up -d
docker compose logs core | grep "Initial setup code"
```

Open `http://<host>:8000`, enter the setup code and create the first admin. Core has already
adopted Edge and Gateway with the adoption tokens. This is an evaluation setup over plain HTTP;
for production read [docs/compose.md](docs/compose.md) (HTTPS in front, trusted proxies, pinned
image versions, backups).

## Images

| Component | Image | Runs as |
|---|---|---|
| Core | `ghcr.io/sajjad-alaa/xguard-core` | UID 10001, no volume (state in PostgreSQL) |
| Edge | `ghcr.io/sajjad-alaa/xguard-proxy` | UID 10001, volume `/etc/xguard/certs` |
| Gateway | `ghcr.io/sajjad-alaa/xguard-gateway` | root with `NET_ADMIN` only, volume `/etc/xguard/certs` |

Tags: `X.Y.Z`, `X.Y`, `X` and `latest` for releases; pre-releases only `X.Y.Z-rcN`. The images
are multi-arch (linux/amd64, linux/arm64) and signed with cosign (keyless, GitHub Actions OIDC):

```bash
cosign verify ghcr.io/sajjad-alaa/xguard-core:2.2.1 \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com \
  --certificate-identity-regexp '^https://github.com/Sajjad-alaa/xguard-core/'
```

Each component repository builds its image with `.github/workflows/container-image.yml` when a
`v*` tag is pushed.

## What changed compared with Defguard

See [docs/changes-from-defguard.md](docs/changes-from-defguard.md). In short: no enterprise
licence; a one-time setup code protects the first-admin wizard; Edge and Gateway always need an
adoption token; Core and Edge believe forwarding headers from loopback only unless told
otherwise; the gateway keeps one nftables table per WireGuard interface; the Core and Edge
images run as an unprivileged user.

## Licence

The files in this repository are under the Apache License 2.0 ([LICENSE](LICENSE), see
[NOTICE.md](NOTICE.md)). The XGuard components they deploy are AGPL-3.0.
