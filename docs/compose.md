# XGuard with docker compose

`docker-compose2.0/docker-compose.yaml` runs Core, Edge, Gateway and PostgreSQL on one host. The
compose project is called `xguard`, so its volumes are `xguard_db`, `xguard_edge-certs` and
`xguard_gateway-certs`.

## Requirements

- Linux with Docker Engine 24+ and the compose plugin (`docker compose`), or Podman 4.9+ with a
  compose provider.
- The WireGuard kernel module on the host (Linux 5.6+ has it built in).
- The nftables modules the gateway uses, loaded on the host: a container cannot load kernel
  modules, and without `nft_masq` masquerading fails with "Could not process rule: No such file
  or directory".

  ```bash
  modprobe -a nft_masq nft_nat nft_ct nft_reject_inet
  printf '%s\n' nft_masq nft_nat nft_ct nft_reject_inet > /etc/modules-load.d/xguard.conf
  ```
- Open ports: 8000/tcp (Core UI, or only to your reverse proxy), 8080/tcp and 443/tcp (Edge),
  80/tcp (only while Edge gets a Let's Encrypt certificate), 51820/udp (WireGuard).

## Settings

Everything is set in `.env` next to the compose file. `.env.example` documents every variable;
`setup.sh` writes a `.env` with generated secrets.

| Variable | Required | Meaning |
|---|---|---|
| `XGUARD_DB_PASSWORD` | yes | PostgreSQL password (used by `db` and Core) |
| `XGUARD_EDGE_ADOPTION_TOKEN` | yes | Edge adoption token. The compose file gives it to Edge (`XGUARD_PROXY_ADOPTION_TOKEN`) and to Core (`XGUARD_ADOPT_EDGE_TOKEN`) |
| `XGUARD_GATEWAY_ADOPTION_TOKEN` | yes | Gateway adoption token, given to the gateway (`XGUARD_GATEWAY_ADOPTION_TOKEN`) and to Core (`XGUARD_ADOPT_GATEWAY_TOKEN`) |
| `XGUARD_SETUP_TOKEN` | no | Setup code for the first admin (16+ characters). Unset: Core prints a new one at each start of the wizard |
| `XGUARD_CORE_TAG`, `XGUARD_PROXY_TAG`, `XGUARD_GATEWAY_TAG` | no | Image tags, default `2` |
| `XGUARD_COOKIE_INSECURE` | no | `true` only while the UI is reached over plain HTTP |
| `XGUARD_TRUSTED_PROXIES`, `XGUARD_PROXY_TRUSTED_PROXIES` | with a reverse proxy | See [Reverse proxy](#reverse-proxy-and-client-ips) |
| `XGUARD_ANDROID_ATTESTATION_SIGNING_CERT_SHA256` | no | Pins the Android app's signing certificate for key attestation |
| `XGUARD_SUBNET` | no | Subnet of the compose network, default `172.30.80.0/24` |

The secrets are only passed to the containers that need them: Edge, which faces the internet,
does not get the database password.

Anything else (for example `XGUARD_RATELIMIT_PERSECOND` for Core or
`XGUARD_PROXY_RATELIMIT_PERSECOND` for Edge) goes into a `docker-compose.override.yaml` next to
the compose file, which `docker compose` merges automatically:

```yaml
services:
  core:
    environment:
      XGUARD_RATELIMIT_PERSECOND: 20
```

## First start

1. `docker compose up -d`. Compose starts the database, Edge and Gateway, waits until they are
   healthy (Edge's health endpoint, the gateway's gRPC port) and then starts Core.
2. Core runs the database migrations and, because `XGUARD_ADOPT_EDGE`/`XGUARD_ADOPT_GATEWAY` are
   set, adopts Edge (`edge:50051`) and Gateway (`gateway:50066`) once, presenting the tokens.
   The log says `Startup auto-adoption for Edge component completed` and the same for the
   Gateway. A wrong token shows as "refused the adoption token"; fix `.env` and
   `docker compose up -d --force-recreate core`.
3. The setup wizard listens on port 8000. Get the code with
   `docker compose logs core | grep "Initial setup code"` (or use `XGUARD_SETUP_TOKEN`), enter it,
   create the admin and finish the wizard.
4. The adoption created the location "Gateway" on WireGuard port 51820 with the endpoint
   `gateway`. In **Locations**, set its endpoint to the host's public address or name, so client
   configurations point at the right place.

## Reverse proxy and client IPs

Put a TLS-terminating reverse proxy (nginx, Caddy, Traefik) in front of Core (UI) and, unless
Edge gets its own certificate, Edge (enrollment portal and client API). Then:

- set `XGUARD_COOKIE_INSECURE=false`;
- bind Core to loopback: `XGUARD_CORE_BIND=127.0.0.1` (and `XGUARD_EDGE_BIND=127.0.0.1` if the
  proxy also serves Edge);
- tell Core and Edge whose `X-Forwarded-For` to believe. **Both trust loopback only by
  default**, and inside a container nothing arrives from loopback. A proxy on the host reaches
  the containers from the compose network's gateway address, `172.30.80.1` with the default
  `XGUARD_SUBNET`:

  ```bash
  XGUARD_TRUSTED_PROXIES=172.30.80.1/32
  XGUARD_PROXY_TRUSTED_PROXIES=172.30.80.1/32
  ```

  A proxy in another container on the same network: its container address. A proxy on another
  machine: its address. Without this, every user shares the proxy's address for rate limits,
  lockouts and the activity log. Do not trust whole private ranges: anyone who can connect from
  such an address could then pick their own client IP.

Edge reads only one forwarding header (`XGUARD_PROXY_CLIENT_IP_HEADER`, default
`x-forwarded-for`; `forwarded` and `x-real-ip` are also accepted) and walks it from the right, so
the proxy must append to it (nginx: `proxy_set_header X-Forwarded-For
$proxy_add_x_forwarded_for;`). WebSockets must be passed through for the remote MFA flows
(`/api/v1/mfa-flow/remote`, `/api/v1/client-mfa/remote`).

## Security notes

- **Adopt over a network you trust.** The adoption handshake between Core and Edge or Gateway is
  plaintext gRPC protected by the adoption token; someone who can read and change that traffic
  during adoption could take over the component. In this compose file it runs over the internal
  compose network and the gRPC ports are not published. After adoption all traffic uses mutual
  TLS with pinned certificates.
- **Adoption tokens** are only needed until adoption. After a successful adoption Edge and the
  gateway delete their stored token file; the environment variable stays in `.env` and is
  harmless, but rotate it if you ever reset and re-adopt a component.
- **Setup code.** Creating the first admin needs the setup code, and only works once. If you set
  `XGUARD_SETUP_TOKEN`, use a long random value.
- **Gateway privileges.** The gateway runs as root inside its container with `NET_ADMIN` (no
  `--privileged`), so it can manage `wg0`, routes and its own nftables table
  (`xguard_<interface>`). It no longer shares one nftables table with other interfaces; a legacy
  shared table is removed only if it filters this gateway's interface alone.
- **Unprivileged Core and Edge.** Core and Edge run as UID 10001. Edge binds 80 and 443 thanks to
  `net.ipv4.ip_unprivileged_port_start=0` in its container (Docker sets this by default; the
  compose file sets it explicitly for Podman).
- **Logs.** Edge prints its generated adoption token once to its own log, never to Core. Core
  prints the setup code; treat both logs as sensitive until setup is done.

## Upgrades

1. Back up the database:
   `docker compose exec db pg_dump -U xguard xguard | gzip > xguard-$(date +%F).sql.gz`.
2. Set the new version in `XGUARD_CORE_TAG`, `XGUARD_PROXY_TAG` and `XGUARD_GATEWAY_TAG` (keep
   the three on the same release), then `docker compose pull && docker compose up -d`. Core runs
   the migrations at start.

### From a Defguard compose installation

The images now run Core and Edge as UID 10001 and the compose file uses named volumes instead
of `./.volumes/`. To keep an existing installation:

- copy the old database directory into the `xguard_db` volume (or `pg_dump` and restore);
- copy `./.volumes/certs/edge` into `xguard_edge-certs` and give it to the Edge user:
  `docker run --rm -v xguard_edge-certs:/c debian:13-slim chown -R 10001:10001 /c`;
- copy `./.volumes/certs/gateway` into `xguard_gateway-certs` (stays root-owned).

Or keep your bind mounts in `docker-compose.override.yaml` and `chown -R 10001:10001` the Edge
directory. Edge and Gateway that were adopted before keep working; components adopted from now
on need the adoption token.

## Test scenarios

`docker-compose.firewall.yaml`, `docker-compose.ha.yaml` (two Edges behind nginx, two gateways
behind Envoy) and `docker-compose.ldap.yaml` (OpenLDAP and Mailpit) are development setups with
fixed passwords and tokens. Do not expose them.
