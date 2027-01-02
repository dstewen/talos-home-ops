---
description: Network architecture — Cilium CNI with BGP/L2, Envoy Gateway (dual gateways), external-dns, cert-manager, and DNS resolution
---

# Networking

The networking stack provides L2/L3 connectivity (Cilium with BGP or L2),
L7 routing (Envoy Gateway with two parallel Gateways), external DNS resolution
(Cloudflare + external-dns), and TLS termination (ECDSA cert-manager).
Each layer is independent and can fail without cascading to the others —
with one exception: Cilium is the CNI, and if it fails, all pods lose
network connectivity.

## Architecture

```
Internet → Cloudflare → Columbina (OVH VPS, Towonel edge) → Towonel tunnel → envoy-external Gateway (LB IP)
LAN      → Router/Gateway                              → envoy-internal  Gateway (LB IP)

Both Gateways share the same GatewayClass (`envoy`) and TLS cert,
but serve different traffic domains and are attached to different
HTTPRoutes. Neither flows into the other — they are parallel.

Traffic flows:

  Internet ──► Cloudflare ──► Columbina (Towonel edge)
                                       │
                                       ▼
                              ┌─────────────────┐
                              │ envoy-external  │  ← LB IP (see table below)
                              │  HTTPRoute → svc│  ← external-facing routes
                              └────────┬────────┘
                                       │
                              ┌────────┴────────┐
                              │   Cilium (eBPF) │
                              │   BGP / L2      │
                              └────────┬────────┘
                                       │
                              ┌────────┴────────┐
                              │ envoy-internal  │  ← LB IP (see table below)
                              │  HTTPRoute → svc│  ← LAN-only routes
                              └────────┬────────┘
                                       │
                              ┌────────┴────────┐
                              │  Pod Network    │
                              └─────────────────┘
```

## Envoy Gateway (Dual Gateways)

Envoy Gateway provides L7 routing via two Gateway resources sharing the
same GatewayClass (`envoy`). They are **parallel**, not sequential —
neither flows into the other.

1. **`envoy-external`** — Public-facing, gets LB IP via `lbipam.cilium.io/ips`
2. **`envoy-internal`** — Internal-only (LAN), same LB IP mechanism but different IP

Apps attach an `HTTPRoute` to `envoy-external` for public services,
to `envoy-internal` for LAN-only services, or to both via a single
`HTTPRoute` with `parentRefs` pointing to both gateways.

### Gateway Configuration

| Cluster | Gateway | LB IP | External Domain | Internal Domain |
|---------|---------|-------|-----------------|-----------------|
| main | envoy-external | 192.168.20.32 | external.davidstewen.com | internal.davidstewen.com |
| main | envoy-internal | 192.168.20.31 | — | internal.davidstewen.com |
| utility | envoy-external | 192.168.20.132 | utility-external.davidstewen.com | utility-internal.davidstewen.com |
| utility | envoy-internal | 192.168.20.131 | — | utility-internal.davidstewen.com |
| test | envoy-external | 192.168.20.232 | test-external.davidstewen.com | test-internal.davidstewen.com |
| test | envoy-internal | 192.168.20.231 | — | test-internal.davidstewen.com |

Both gateways listen on ports 80 (HTTP) and 443 (HTTPS) and use the same
TLS certificate (`davidstewen-com-tls`). The external gateway has the
annotation `external-dns.kubernetes.io/target` set so external-dns writes
Cloudflare records; the internal gateway does not.

### TLS Certificate

**Certificate** (`kubernetes/apps/base/network/certificates/certificate/certificate.yaml`):
- Name: `davidstewen-com-tls`
- DNS names: `*.davidstewen.com` and `davidstewen.com` (wildcard + apex)
- Duration: 160h (short-lived via `shortlived` profile)
- Issuer: `letsencrypt-production` (Let's Encrypt ACME)
- Key: ECDSA 256-bit (not RSA)
- Rotation: Always

**ClusterIssuer** (`kubernetes/apps/base/cert-manager/cert-manager/clusterissuer.yaml`):
- Production: `https://acme-v02.api.letsencrypt.org/directory`
- Staging: `https://acme-staging-v02.api.letsencrypt.org/directory`
- Solver: Cloudflare DNS-01
- DNS zone: `davidstewen.com` (replaced by Kustomize `${DNS_ZONE}`)

### Envoy Proxy Settings

**BackendTrafficPolicy** (applies to both gateways):
- Compression: Brotli, Gzip, Zstd
- TCP keepalive: 60s idle, 10s interval, 3 probes
- HTTP timeout: connection idle 4s, request timeout 0s (no limit), stream idle 1h

**ClientTrafficPolicy** (applies to both gateways):
- Client IP detection: `X-Forwarded-For` trusted CIDR `10.42.0.0/16`
- HTTP/2: `onInvalidMessage: TerminateStream`
- TLS min version: 1.2, ALPN: h2, http/1.1
- TCP keepalive: 60s idle, 10s interval, 3 probes
- HTTP idle timeout: 600s

### HTTP to HTTPS Redirect

An `HTTPRoute` named `https-redirect` is attached to both gateways' HTTP
listeners, performing 301 redirects from HTTP to HTTPS. It has the
annotation `external-dns.kubernetes.io/controller: none` so no DNS
records are created.

## Cilium (eBPF CNI)

Cilium is the container network interface (CNI) for all three clusters.
It provides:

- Pod-to-pod networking via eBPF (no kube-proxy needed, `kubeProxyReplacement: true`)
- Network policies via CiliumNetworkPolicy CRDs (L3/L4)
- LoadBalancer service exposure via `lbipam.cilium.io/ips` annotations
- BGP peering (main, utility) or L2 announcements (test)
- Hubble observability (network traffic flow monitoring)
- Auto-direct node routes (`autoDirectNodeRoutes: true`)

### Why Cilium

Cilium was chosen over Calico/Flannel for three reasons:

1. **eBPF performance.** No iptables rules, no NAT hairpinning, no
   kube-proxy CPU overhead. At this cluster's scale (~400 pods),
   the performance difference is modest, but eBPF is future-proof.

2. **Gateway API integration.** Cilium natively supports Kubernetes
   Gateway API, which Envoy Gateway also uses. This reduces the
   complexity of the networking stack.

3. **Built-in BGP/L2.** Cilium handles LoadBalancer IP advertisement
   natively via BGP or L2 announcements — no separate BIRD or
   metallb needed.

### BGP Configuration

Main and utility clusters peer with the upstream router via Cilium BGP:

| Cluster | Local ASN | Peer ASN | Peer Address | Peer Subnet |
|---------|-----------|----------|--------------|-------------|
| main | 64514 | 64513 | 192.168.1.1 | 192.168.10.0/24 |
| utility | 65002 | 65000 | 10.200.15.1 | 10.200.15.0/24 |

**Test cluster** uses L2 announcements instead of BGP (single node,
no BGP router available). It has a `CiliumL2AnnouncementPolicy` on
interface `bond0`.

**LoadBalancer IP Pool** — all three clusters share the same pool:
`CiliumLoadBalancerIPPool` at `192.168.20.0/24`. The pool is configured
per-cluster at `kubernetes/apps/<cluster>/kube-system/cilium/networking.yaml`.

### MTU Configuration

The management network MTU is 1500 (standard Ethernet) for all nodes.
The DGX Spark nodes have ConnectX-7 fabric ports configured at MTU 9000,
but these are on a separate interface (enp1s0f1np1, enP2p1s0f1np1) and
not part of the Cilium pod network.

### Network Policies

NetworkPolicies are deployed per-namespace. The pattern is:
1. **Default deny:** All ingress/egress traffic is denied by default
2. **Explicit allow:** Each namespace has an allow policy specifying
   which pods can communicate with which other pods
3. **L3/L4 only:** Current policies use IP/CIDR selectors, not eBPF L7
   features. L7 policies are available but not yet used.

## Multus (Secondary Pod Networks)

[Multus](https://github.com/k8snetworkplumbingwg/multus-cni) provides
secondary pod networks on the main and utility clusters. It is deployed
in `kubernetes/apps/base/network/multus/` and used by a handful of
applications that need to cross their normal network boundary
(qBittorrent, SABnzbd, Matter Server).

## external-dns (Cloudflare)

external-dns manages Cloudflare DNS records via annotations on Gateway
and HTTPRoute resources. The `cloudflare-dns` HelmRelease
(`kubernetes/apps/base/network/cloudflare-dns/`) runs the external-dns
controller with a Cloudflare provider.

### How It Works

1. Envoy Gateways get LB IPs via `lbipam.cilium.io/ips` annotations
2. The `envoy-external` Gateway has
   `external-dns.kubernetes.io/target: <domain>.davidstewen.com`
   set so external-dns knows where to point DNS records
3. Apps get their own subdomains via `external-dns.kubernetes.io/hostname`
   on HTTPRoute resources
4. external-dns writes records to Cloudflare

### DNS Records

The DNS hierarchy:

```
<service>.<cluster-suffix>.davidstewen.com
  └── Cloudflare DNS → HTTPRoute hostname annotation
     └── routes to service in namespace
```

**Cluster suffixes:**

| Cluster | External Domain | Example (Grafana) |
|---------|-----------------|-------------------|
| main | external.davidstewen.com | grafana.davidstewen.com |
| utility | utility-external.davidstewen.com | grafana-utility.davidstewen.com |
| test | test-external.davidstewen.com | grafana-test.davidstewen.com |

### HTTPRoute Attachment

Apps attach to one or both gateways via the `parentRefs` field:

- **envoy-external only** — public-facing services (Grafana, OpenClaw, etc.)
- **envoy-internal only** — LAN-only services (admin tools, internal APIs)
- **Both gateways** — services accessible from both LAN and external
  (a single HTTPRoute lists both in `parentRefs`)

### Example HTTPRoute (envoy-external)

```yaml
apiVersion: gateway.networking.k8s.io/v1
kind: HTTPRoute
metadata:
  name: grafana
spec:
  parentRefs:
  - name: envoy-external
    namespace: network
  hostnames:
  - "grafana.davidstewen.com"
  rules:
  - matches:
    - path:
        type: PathPrefix
        value: /
    backendRefs:
    - name: grafana
      port: 80
```

## DNS Resolution

### Pi-hole (Local Network DNS)

Pi-hole at `192.168.10.195` provides local network DNS resolution for
non-Kubernetes services. It handles:

- IoT device hostname resolution
- Local development hostnames
- Blocking ads and tracking domains

A planned in-cluster Pi-hole instance on the utility cluster will run
alongside the in-cluster UniFi controller, but DNS will remain with
Pi-hole.

### CoreDNS (in-cluster)

CoreDNS runs in `kube-system` and provides in-cluster DNS resolution.
It follows the standard Kubernetes DNS pattern:

```
<service>.<namespace>.svc.cluster.local
```

For example:
- `grafana.observability.svc.cluster.local`
- `nvidia-router-proxy.llm.svc.cluster.local` (llmKube model router)

### DNS Resolution Summary

| Zone | Resolved By | Purpose |
|------|-------------|---------|
| `*.davidstewen.com` | Cloudflare + external-dns (cloudflare-dns) | External-facing services |
| `<svc>.<ns>.svc.cluster.local` | CoreDNS | In-cluster service discovery |
| `*.local` / `*.internal` (LAN) | Pi-hole (192.168.10.195) | Non-Kubernetes local services |

## References

- [Envoy Gateway config](../../kubernetes/apps/base/network/envoy-gateway/config/envoy.yaml) — gateway, TLS, traffic policies
- [Certificate config](../../kubernetes/apps/base/network/certificates/certificate/certificate.yaml) — ECDSA cert, shortlived
- [ClusterIssuer config](../../kubernetes/apps/base/cert-manager/cert-manager/clusterissuer.yaml) — Let's Encrypt, Cloudflare DNS-01
- [Main BGP config](../../kubernetes/apps/main/kube-system/cilium/networking.yaml) — BGP peers, LB pool, announcements
- [Utility BGP config](../../kubernetes/apps/utility/kube-system/cilium/networking.yaml) — BGP peers, LB pool, announcements
- [Test L2 config](../../kubernetes/apps/test/kube-system/cilium/networking.yaml) — L2 announcements, LB pool
