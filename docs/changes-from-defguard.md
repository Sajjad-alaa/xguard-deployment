# What changed compared with Defguard

XGuard follows Defguard 2.2.0 with the enterprise code removed (everything is AGPL-3.0) and its
features rebuilt as XGuard code. For deployments the differences are:

## No licence

There is no licence key, licence server or enterprise tier. Multiple Edges and Gateways,
external OpenID, LDAP and directory sync, firewall rules and the other former enterprise
features are always available. Nothing in the deployment needs outbound access to a licence
server.

## Setup code for the first admin

Until the first admin exists, Core's setup wizard asks for a one-time code that Core prints at
startup:

```
Initial setup code: ABCD-EFGH-JKMN-PQRS-TVWX - enter it on the first screen of the setup wizard
```

A new code is printed every time the wizard starts. To script an installation set
`XGUARD_SETUP_TOKEN` (16+ characters; `setup.sh` does). Creating the admin works once. The
wizard listens on all addresses inside a container (the published port decides who reaches it)
and on loopback otherwise (`XGUARD_SETUP_BIND_ADDRESS` changes it).

## Adoption tokens for Edge and Gateway

Edge and Gateway accept adoption only from a Core that presents their adoption token (gRPC
header `x-xguard-adoption-token`, compared in constant time):

| Component | Token setting | Without it |
|---|---|---|
| Edge | `XGUARD_PROXY_ADOPTION_TOKEN` | generated at first start, stored in `<cert dir>/adoption_token` (0600) and printed once: `Edge adoption token: ...` |
| Gateway | `XGUARD_GATEWAY_ADOPTION_TOKEN` | generated the same way: `Gateway adoption token: ...` |

Give Core the token in the wizard's **Adoption Token** field, or for automatic adoption with
`XGUARD_ADOPT_EDGE_TOKEN` and `XGUARD_ADOPT_GATEWAY_TOKEN` next to `XGUARD_ADOPT_EDGE` and
`XGUARD_ADOPT_GATEWAY`. The compose file and the Helm chart wire matching tokens on both sides,
so automatic adoption works out of the box. After a successful adoption the stored token file is
deleted.

**Upgrading:** an Edge started without a token used to accept any Core. Read the token from its
log or certificate directory before adopting it again.

The adoption handshake is still plaintext gRPC: adopt over the same host, a private network, a
VPN or an SSH tunnel. After adoption everything uses mutual TLS.

## Client IPs: loopback-only trusted proxies

Edge (`XGUARD_PROXY_TRUSTED_PROXIES`, default `127.0.0.0/8,::1/128`) and Core
(`XGUARD_TRUSTED_PROXIES`, default loopback) read a forwarding header only when the TCP peer is
a trusted proxy. Private networks are **no longer trusted by default**. Containers see a reverse
proxy on the host as the network gateway (for example `172.30.80.1`), so set the variable to
that address, the proxy container's address, or the ingress controller's addresses in
Kubernetes. Otherwise all users share the proxy's address for rate limits and lockouts. Edge
reads one header (`XGUARD_PROXY_CLIENT_IP_HEADER`, default `x-forwarded-for`) from the right.
Edge's rate limit defaults to 20 requests per second with a burst of 60 per client (per /64 for
IPv6).

## Gateway: one nftables table per interface

The gateway keeps its firewall in its own table per WireGuard interface (`xguard_<interface>`)
instead of one shared table, so several gateways on one host no longer overwrite each other. A
legacy shared table is removed only when every interface it filters belongs to this gateway.
The container needs only `NET_ADMIN`; the old charts' `privileged: true` and `SYS_MODULE` are
gone, so the host must have `nft_masq`, `nft_nat`, `nft_ct` and `nft_reject_inet` loaded.

## Android key attestation

`XGUARD_ANDROID_ATTESTATION_SIGNING_CERT_SHA256` (64 hex characters, comma-separated) pins the
signing certificate of the XGuard Android app. Until it is set, Core checks only the package
name and logs a warning at start. Set it once the release signing digest is known.

## Container images

- Images are `ghcr.io/sajjad-alaa/xguard-core`, `xguard-proxy` and `xguard-gateway`, multi-arch
  and cosign-signed. There are no `dev` or `pre-release` floating tags; pin `X.Y.Z`.
- Core and Edge run as UID 10001 (Defguard's ran as root). Edge's certificate volume must be
  writable by that user: named volumes get the right owner automatically, bind mounts need
  `chown -R 10001:10001`.
- Core's image has no volume; its state is in PostgreSQL. `XGUARD_SECRET_KEY` and
  `XGUARD_OPENID_KEY` are only read when migrating a Defguard 1.x installation; new installations
  generate both keys in the database. `XGUARD_AUTH_SECRET`, `XGUARD_GATEWAY_SECRET`,
  `XGUARD_YUBIBRIDGE_SECRET` and `XGUARD_WEBAUTHN_RP_ID` are not used any more.

## Edge hardening that needs no configuration

Edge refuses HTTPS certificates that do not parse or do not match their key and keeps serving;
it closes connections that do not send their headers within 10 seconds; its remote MFA
WebSockets accept frames up to 64 KiB; it no longer logs e-mail addresses or phone numbers at
INFO. Core treats every Edge as untrusted (no unsolicited certificates, per-Edge request limits
and queues, per-Edge cookie keys), so with several Edges behind one load balancer use sticky
sessions.
