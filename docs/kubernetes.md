# XGuard on Kubernetes (Helm)

Three charts live in `charts/`:

- `xguard`: Core and (by default) the Bitnami PostgreSQL chart, plus optional Edge and Gateway as
  sub-charts (`xguard-proxy.enabled`, `xguard-gateway.enabled`);
- `xguard-proxy`: Edge on its own (for example in another cluster or namespace);
- `xguard-gateway`: a gateway on its own.

No XGuard chart repository is published yet, so install from a checkout. The Edge and Gateway
sub-charts are referenced as `file://../xguard-proxy` and `file://../xguard-gateway`:

```bash
git clone https://github.com/Sajjad-alaa/xguard-deployment && cd xguard-deployment
helm dependency build charts/xguard          # packs the sub-charts, fetches postgresql
helm install xguard charts/xguard -n xguard --create-namespace \
  --set xguard-proxy.enabled=true --set xguard-gateway.enabled=true \
  --set postgresql.image.tag=<a fixed PostgreSQL 18 tag> \
  --set publicUrl=https://vpn.example.com --set ingress.web.host=vpn.example.com
```

Image tags default to the chart's `appVersion`; set `image.tag` (and the sub-charts'
`image.tag`) to pin another release.

## Adoption

With both sub-charts enabled and `autoAdoption.enabled` (default), the chart:

1. creates the Secret `<release>-xguard-adoption` with random `edge` and `gateway` tokens
   (kept across upgrades and on uninstall); Edge and Gateway read their token from it
   (`XGUARD_PROXY_ADOPTION_TOKEN`, `XGUARD_GATEWAY_ADOPTION_TOKEN`);
2. gives Core `XGUARD_ADOPT_EDGE`/`XGUARD_ADOPT_GATEWAY` pointing at pod 0 of each StatefulSet
   (`<name>-0.<name>-grpc-headless.<namespace>.svc`) and the tokens as
   `XGUARD_ADOPT_EDGE_TOKEN`/`XGUARD_ADOPT_GATEWAY_TOKEN`;
3. runs an init container in the Core pod that waits (up to `autoAdoption.waitTimeoutSeconds`)
   until both gRPC ports accept connections, since Core tries the adoption once at first start.

Further replicas (`replicaCount` > 1) and components installed with the stand-alone charts are
adopted in Core's wizard. Their token is in the Secret, or, when `adoptionToken.existingSecret`
is empty, in the component's log at first start (`Edge adoption token: ...`,
`Gateway adoption token: ...`).

To bring your own Secret, set `autoAdoption.existingSecret` **and** the sub-charts'
`adoptionToken.existingSecret` to its name (keys `edge` and `gateway`).

The setup code for the first admin is printed in Core's log
(`kubectl logs deploy/<release>-xguard | grep "Initial setup code"`) unless
`setupToken.existingSecret` names a Secret with the key `setup-token`.

## Values that matter

| Value | Default | Notes |
|---|---|---|
| `trustedProxies`, `xguard-proxy.trustedProxies` | empty (loopback only) | Set to the ingress controller's pod addresses or the pod CIDR, or every user shares the controller's IP for rate limits and lockouts |
| `xguard-proxy.clientIpHeader` | `x-forwarded-for` | The one header Edge reads |
| `androidAttestationSigningCertSha256` | empty | Pins the XGuard Android app's signing certificate |
| `probeScheme` | `HTTP` | `HTTPS` once Core serves its own certificate |
| `ingress.grpc.enabled` | `false` | Core's gRPC port only serves the YubiKey provisioning worker |
| `cookie.insecure` | `false` | Keep `false`; serve the UI over HTTPS |
| `xguard-gateway.service.wireguard` | `ClusterIP`, port/targetPort 51820 | Use `LoadBalancer` or `NodePort`; `targetPort` must be the location's port in Core |
| `existingJwtSecret`, `existingOpenIdSecret` | empty | Only for migrating a Defguard 1.x installation (old secret key and OpenID key) |

## Security context

- **Core** and **Edge** run as UID/GID 10001 with `runAsNonRoot`, a read-only root filesystem
  (an `emptyDir` on `/tmp`), no capabilities and `RuntimeDefault` seccomp. Edge's pod sets the
  safe sysctl `net.ipv4.ip_unprivileged_port_start=0` so it can bind 80 and 443; `fsGroup: 10001`
  makes its certificate volume writable.
- **Gateway** runs as root in the container with only `NET_ADMIN` added (no longer
  `privileged` or `SYS_MODULE`). The node needs the WireGuard kernel module (Linux 5.6+), or set
  `userspace: "true"`, and the nftables modules `nft_masq`, `nft_nat`, `nft_ct` and
  `nft_reject_inet` loaded (a container cannot load them). IPv4 forwarding is inherited from the node; IPv6 forwarding needs the
  unsafe sysctl `net.ipv6.conf.all.forwarding` allowed on the kubelet. Its probes check the gRPC
  port, because `/health` (enable with `healthCheck.enabled`) answers 503 until Core is connected.

## Chart.lock

`charts/xguard/Chart.lock` must match the dependencies. After changing them run:

```bash
helm dependency update charts/xguard
```

which rewrites `Chart.lock` and the archives in `charts/xguard/charts/`.
