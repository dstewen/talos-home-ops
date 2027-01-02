---
description: Network architecture — Cilium CNI, Envoy Gateway, external-dns, cert-manager, and DNS resolution
---

# Networking

The networking stack provides L2/L3 connectivity (Cilium), L7 routing
(Envoy Gateway), external DNS resolution (Cloudflare + external-dns),
and TLS termination (cert-manager). Each layer is independent and can
fail without cascading to the others — with one exception: Cilium is
the CNI, and if it fails, all pods lose network connectivity.

## Architecture

```
                    ┌─────────────────┐
                    │   Cloudflare     │
                    │   (external DNS) │
                    └───────┬─────────┘
                            │ *.davidstewen.com
              ┌─────────────▼──────────────┐
              │  Envoy Gateway             │
              │  (TLS termination)         │
              │  HTTPRoute → <namespace>/  │
              └─────────────┬──────────────┘
                            │
              ┌─────────────▼──────────────┐
              │  Cilium (eBPF CNI)         │
              │  - Pod networking           │
              │  - NetworkPolicies          │
              │  - LoadBalancer (MetalLB)   │
              └─────────────┬──────────────┘
                            │
              ┌─────────────▼──────────────┐
              │  Pi-hole (192.168.10.195)   │
              │  (internal DNS resolution)  │
              └────────────────────────────┘
```

**DNS hierarchy:**

```
External: <service>.davidstewen.com
          └── Cloudflare DNS → external-dns TXT records
             └── points to Envoy Gateway IP (LoadBalancer)

Internal: <service>.<namespace>.svc.cluster.local
          └── CoreDNS (via Cilium CNI)

Local:    <service>.local
          └── Pi-hole (192.168.10.195) for non-K8s services
```

## Cilium (eBPF CNI)

Cilium is the container network interface (CNI) for all three clusters.
It provides:

- Pod-to-pod networking via eBPF (no kube-proxy needed)
- Network policies via CiliumNetworkPolicy CRDs (L3/L4 + L7)
- LoadBalancer service exposure via MetalLB integration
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

The management network MTU is 1500 (standard Ethernet). The DGX Spark
nodes have ConnectX-7 fabric ports configured at MTU 9000, but these
are separate from the Cilium pod network.

**Decision:** Leave Cilium MTU at 1500. Jumbo frames (9000) on the
pod network would require all switches to support jumbo frames end-to-end.
The management network doesn't support jumbo frames, so pod traffic
on the pod network would be fragmented at the switch boundary.

Not worth the complexity for the current workload volume.

### Network Policies

NetworkPolicies are deployed per-namespace via the `network` HelmRelease
in each cluster. The pattern is:

1. **Default deny:** All ingress/egress traffic is denied by default
2. **Explicit allow:** Each namespace has an allow policy that specifies
   which pods can communicate with which other pods
3. **L3/L4 only:** Current policies use IP/CIDR selectors, not eBPF L7
   features. L7 policies are available but not yet used.

## Envoy Gateway (Ingress Controller)

Envoy Gateway is the ingress controller, providing:

- HTTPRoute-based routing (Kubernetes Gateway API)
- TLS termination with cert-manager managed certificates
- LoadBalancer service exposure (MetalLB IP allocation)
- Per-route certificate management

### Why Envoy Gateway

Envoy Gateway was chosen over nginx-ingress and Traefik for:

1. **Gateway API support.** The Kubernetes Gateway API is the modern
   standard for ingress. Envoy Gateway is one of the first production-ready
   implementations. It allows declarative routing without custom Ingress
   resources.

2. **HTTPRoute.** HTTPRoute provides a more structured, Kubernetes-native
   routing model than Ingress annotations. It supports header-based routing,
   header modification, and multiple backend references.

3. **Performance.** Envoy is a production-grade proxy used at scale by
   Lyft, Google, and others. It handles TLS termination efficiently and
   supports advanced features like circuit breaking and retries.

### HTTPRoute Pattern

HTTPRoutes are deployed per-application in each namespace. The pattern is:

```yaml
apiVersion: gateway.networking.k8s.io/v1
kind: HTTPRoute
metadata:
  name: grafana
  namespace: observability
spec:
  parentRefs:
  - name: envoy-gateway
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

**Cluster-specific subdomains:** All three clusters share the same domain
(`davidstewen.com`) with cluster-specific subdomain suffixes:

| Cluster | Suffix | Example (Grafana) |
|---------|--------|-------------------|
| main | (empty) | `grafana.davidstewen.com` |
| utility | `-utility` | `grafana-utility.davidstewen.com` |
| test | `-test` | `grafana-test.davidstewen.com` |

### TLS Termination

TLS certificates are managed by cert-manager. The Envoy Gateway
configuration references a certificate resource:

```yaml
spec:
  certificateRef:
    name: davidstewen-tls
    kind: Certificate
```

The certificate is a wildcard: `*.davidstewen.com`, issued by cert-manager
via Cloudflare DNS-01 challenge.

## external-dns (Cloudflare)

external-dns manages Cloudflare DNS records for services exposed via
Envoy Gateway's LoadBalancer service.

### How It Works

1. Envoy Gateway creates a LoadBalancer service with a MetalLB IP
2. external-dns watches for LoadBalancer IP changes
3. external-dns writes TXT records to Cloudflare: `k8s.<cluster>.<record_type>-`
4. The TXT record contains the hostname that Cloudflare should return
5. Cloudflare returns the hostname to DNS resolvers
6. The hostname resolves to the Envoy Gateway IP

**Example flow for `grafana.davidstewen.com`:**

```
DNS query: grafana.davidstewen.com
  → Cloudflare DNS
  → Returns CNAME: k8s.main.<external-dns TXT identifier>
  → Resolves to: Envoy Gateway MetalLB IP
```

### DNS Records

external-dns creates two types of records:

- **TXT records:** `k8s.main.<record_type>-<hash>.davidstewen.com` — These
  are the intermediate records that external-dns writes. They contain the
  target hostname.
- **CNAME records:** `<service>.<suffix>.davidstewen.com` — These are the
  user-facing records that resolve to the TXT records.

The TXT records use a hash to avoid collisions between clusters. Each
cluster writes to its own TXT record namespace: `k8s.main`, `k8s.utility`,
`k8s.test`.

## Cert-manager

cert-manager handles TLS certificate issuance and renewal. It uses:

- **Issuer:** Cloudflare DNS-01 challenge provider
- **Certificate:** Wildcard `*.davidstewen.com`
- **Secret:** TLS secret mounted into Envoy Gateway

### Certificate Lifecycle

```
1. cert-manager creates DNS-01 challenge
2. Cloudflare webhook writes TXT record to Cloudflare API
3. Cloudflare verifies TXT record
4. Let's Encrypt issues certificate
5. cert-manager stores certificate in K8s Secret
6. Envoy Gateway mounts Secret and serves TLS
```

### Wildcard Certificate

The cluster uses a single wildcard certificate: `*.davidstewen.com`.
This certificate covers all services across all clusters (main, utility,
test) since they all use the same domain with different subdomains.

**Why wildcard:** Simpler management. One certificate to renew, one
secret to mount. The alternative (per-service certificates) would require
managing hundreds of certificates and secrets.

## Internal DNS

### CoreDNS (in-cluster)

CoreDNS runs in `kube-system` and provides in-cluster DNS resolution.
It follows the standard Kubernetes DNS pattern:

```
<service>.<namespace>.svc.cluster.local
```

For example:
- `grafana.observability.svc.cluster.local`
- `api.main-utility.davidstewen.com` (if external-dns is configured for internal resolution)

### Pi-hole (physical)

Pi-hole at `192.168.10.195` provides local network DNS resolution for
non-Kubernetes services. It handles:

- IoT device hostname resolution
- Local development hostnames
- Blocking ads and tracking domains

**Planned:** A second Pi-hole instance will be deployed in-cluster to
provide internal DNS resolution for Kubernetes services. This is not yet
configured. The second instance would be deployed as a headless service
and configured to forward all external DNS queries to Cloudflare.

## DNS Resolution Summary

| Zone | Resolved By | Purpose |
|------|-------------|---------|
| `*.davidstewen.com` | Cloudflare + external-dns | External-facing services |
| `<svc>.<ns>.svc.cluster.local` | CoreDNS | In-cluster service discovery |
| `*.local` (local network) | Pi-hole | Non-Kubernetes local services |

## References

- [Cilium documentation](https://docs.cilium.io/)
- [Envoy Gateway documentation](https://gateway.envoyproxy.io/)
- [external-dns documentation](https://github.com/kubernetes-sigs/external-dns)
- [cert-manager documentation](https://cert-manager.io/)
