---
description: Network architecture — Cilium CNI, Envoy Gateway (dual gateways), external-dns, cert-manager, and DNS resolution
---

# Networking

The networking stack provides L2/L3 connectivity (Cilium), L7 routing
(Envoy Gateway with dual gateways), external DNS resolution (Cloudflare
+ external-dns), and TLS termination (ECDSA cert-manager). Each layer
is independent and can fail without cascading to the others — with one
exception: Cilium is the CNI, and if it fails, all pods lose network
connectivity.

## Architecture

```
                    ┌─────────────────┐
                    │   Cloudflare     │
                    │   (external DNS) │
                    └───────┬─────────┘
                            │ *.davidstewen.com
                            │
              ┌─────────────▼──────────────┐
              │  Envoy Gateway (external)  │
              │  LB IP: 192.168.20.32      │
              │  TLS: davidstewen-com-tls  │
              │  HTTPRoute → <namespace>/  │
              └─────────────┬──────────────┘
                            │
              ┌─────────────▼──────────────┐
              │  Envoy Gateway (internal)  │
              │  LB IP: 192.168.20.31      │
              │  TLS: davidstewen-com-tls  │
              │  (same gateway class)      │
              └─────────────┬──────────────┘
                            │
              ┌─────────────▼──────────────┐
              │  Cilium (eBPF CNI)         │
              │  - Pod networking           │
              │  - NetworkPolicies          │
              │  - LoadBalancer (lbipam)    │
              └─────────────┬──────────────┘
                            │
              ┌─────────────▼──────────────┐
              │  Pi-hole (192.168.10.195)   │
              │  (internal DNS resolution)  │
              └────────────────────────────┘
```

## Envoy Gateway (Dual Gateways)

Envoy Gateway provides L7 routing via two Gateway resources sharing the
same GatewayClass (`envoy`):

1. **`envoy-external`** — Public-facing, gets LB IP via `lbipam.cilium.io/ips`
2. **`envoy-internal`** — Internal-only, same LB IP mechanism but different IP

Both gateways listen on ports 80 (HTTP) and 443 (HTTPS) and use the same
TLS certificate (`davidstewen-com-tls`).

### Gateway Configuration

**Main cluster:**
| Gateway | LB IP | External Domain | Internal Domain |
|---------|-------|-----------------|-----------------|
| envoy-external | 192.168.20.32 | external.davidstewen.com | internal.davidstewen.com |
| envoy-internal | 192.168.20.31 | (same as external) | (same as internal) |

**Utility cluster:**
| Gateway | LB IP | External Domain | Internal Domain |
|---------|-------|-----------------|-----------------|
| envoy-external | 192.168.20.132 | utility-external.davidstewen.com | utility-internal.davidstewen.com |
| envoy-internal | 192.168.20.131 | (same as external) | (same as internal) |

**Test cluster:**
| Gateway | LB IP | External Domain | Internal Domain |
|---------|-------|-----------------|-----------------|
| envoy-external | 192.168.20.232 | test-external.davidstewen.com | test-internal.davidstewen.com |
| envoy-internal | 192.168.20.231 | (same as external) | (same as internal) |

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

**BackendTrafficPolicy:**
- Compression: Brotli, Gzip, Zstd
- TCP keepalive: 60s idle, 10s interval, 3 probes
- HTTP timeout: connection idle 4s, request timeout 0s (no limit), stream idle 1h

**ClientTrafficPolicy:**
- Client IP detection: `X-Forwarded-For` trusted CIDR `10.42.0.0/16`
- HTTP/2: `onInvalidMessage: TerminateStream`
- TLS min version: 1.2, ALPN: h2, http/1.1
- TCP keepalive: 60s idle, 10s interval, 3 probes
- HTTP idle timeout: 600s

### HTTP to HTTPS Redirect

An `HTTPRoute` named `https-redirect` is attached to both gateways' HTTP
listeners, performing 301 redirects from HTTP to HTTPS with no external-dns
(`external-dns.kubernetes.io/controller: none` annotation).

## Cilium (eBPF CNI)

Cilium is the container network interface (CNI) for all three clusters.
It provides:

- Pod-to-pod networking via eBPF (no kube-proxy needed)
- Network policies via CiliumNetworkPolicy CRDs (L3/L4 + L7)
- LoadBalancer service exposure via `lbipam.cilium.io/ips` annotations
- Hubble observability (network traffic flow monitoring)

### Why Cilium

Cilium was chosen over Calico/Flannel for three reasons:

1. **eBPF performance.** No iptables rules, no NAT hairpinning, no
   kube-proxy CPU overhead. At this cluster's scale (~400 pods),
   the performance difference is modest, but eBPF is future-proof.

2. **L7 NetworkPolicies.** Cilium supports HTTP/L7 policies that can
   restrict traffic by method, path, and header. This is valuable
   for security-sensitive workloads (APIs, authentication services).

3. **Gateway API integration.** Cilium natively supports Kubernetes
   Gateway API, which Envoy Gateway also uses. This reduces the
   complexity of the networking stack.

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

## external-dns (Cloudflare)

external-dns manages Cloudflare DNS records via annotations on Gateway
and HTTPRoute resources.

### How It Works

1. Envoy Gateways get LB IPs via `lbipam.cilium.io/ips` annotations
2. Gateways get external-dns hostname via
   `external-dns.kubernetes.io/target` annotations
3. external-dns writes records to Cloudflare
4. Apps get their own subdomains via `external-dns.kubernetes.io/hostname`
   on HTTPRoute resources

### DNS Records

The DNS hierarchy:

```
<service>.<cluster-suffix>.davidstewen.com
  └── Cloudflare DNS → HTTPRoute hostname annotation
     └── routes to service in namespace
```

**Cluster suffixes:**

| Cluster | Gateway Domain | Example (Grafana) |
|---------|---------------|-------------------|
| main | external.davidstewen.com | grafana.davidstewen.com |
| utility | utility-external.davidstewen.com | grafana-utility.davidstewen.com |
| test | test-external.davidstewen.com | grafana-test.davidstewen.com |

### Example HTTPRoute

```yaml
apiVersion: gateway.networking.k8s.io/v1
kind: HTTPRoute
metadata:
  name: grafana
  annotations:
    external-dns.kubernetes.io/hostname: "grafana.davidstewen.com"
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

## Pi-hole (Local Network)

Pi-hole at `192.168.10.195` provides local network DNS resolution for
non-Kubernetes services. It handles:

- IoT device hostname resolution
- Local development hostnames
- Blocking ads and tracking domains

An exporter (`nut-exporter`) is exposed at `exporters.davidstewen.com`
for monitoring the NUT/UPS system.

## Internal DNS

### CoreDNS (in-cluster)

CoreDNS runs in `kube-system` and provides in-cluster DNS resolution.
It follows the standard Kubernetes DNS pattern:

```
<service>.<namespace>.svc.cluster.local
```

For example:
- `grafana.observability.svc.cluster.local`
- `nvidia-router-proxy.llm.svc.cluster.local` (llmKube model router)

## DNS Resolution Summary

| Zone | Resolved By | Purpose |
|------|-------------|---------|
| `*.davidstewen.com` | Cloudflare + external-dns | External-facing services |
| `<svc>.<ns>.svc.cluster.local` | CoreDNS | In-cluster service discovery |
| `*.local` (local network) | Pi-hole (192.168.10.195) | Non-Kubernetes local services |

## References

- [Envoy Gateway config](../../kubernetes/apps/base/network/envoy-gateway/config/envoy.yaml) — gateway, TLS, traffic policies
- [Certificate config](../../kubernetes/apps/base/network/certificates/certificate/certificate.yaml) — ECDSA cert, shortlived
- [ClusterIssuer config](../../kubernetes/apps/base/cert-manager/cert-manager/clusterissuer.yaml) — Let's Encrypt, Cloudflare DNS-01
- [External-dns exporter](../../kubernetes/apps/base/observability/exporters/nut-exporter/helmrelease.yaml) — NUT monitoring
