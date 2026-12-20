---
description: Network architecture — gateways, routing, DNS, BGP, and LoadBalancer IP management
---

# Networking

Network architecture and configuration across the home clusters.

## Gateway API

[Envoy Gateway](https://www.envoyproxy.io/docs/envoy/latest/start/virtual-services/) implements the
Kubernetes Gateway API for L7 ingress via the `envoy` GatewayClass. Two Gateways serve different
traffic domains:

### Gateways

| Gateway | Exposure | DNS target | Listener |
|---------|----------|------------|----------|
| `envoy-internal` | LAN only | `internal.davidstewen.com` | HTTP :80, HTTPS :443 |
| `envoy-external` | Via Towonel → OVH VPS | `external.davidstewen.com` | HTTP :80, HTTPS :443 |

Both gateways share the same TLS certificate (`davidstewen-com-tls`). HTTP→HTTPS redirect
is enforced via a shared `https-redirect` HTTPRoute on port 80 of both gateways.

### Traffic policies

Shared across both gateways via `BackendTrafficPolicy` and `ClientTrafficPolicy`:

- **Compression**: Brotli, Gzip, Zstd
- **Keepalive**: TCP 60s idle, 10s interval, 3 probes
- **Timeouts**: HTTP connection idle 4s, stream idle 1h, client idle 600s
- **Client IP**: extracted from `X-Forwarded-For` (trusted: pod CIDR `10.42.0.0/16`)
- **HTTP/2**: invalid messages terminated; ALPN: h2 + http/1.1
- **TLS**: min version 1.2

## Pod and Service Networks

| CIDR | Purpose | Scope |
|------|---------|-------|
| `10.42.0.0/16` | Pod CIDR (Cilium native routing) | All clusters |
| `10.43.0.0/16` | Service CIDR | All clusters |
| `10.43.0.10` | CoreDNS Service IP | All clusters |

## Node Management Network

| Subnet | Purpose |
|--------|---------|
| `10.200.15.0/24` | Node management (Talos nodes, switches, infrastructure) |

Each node has a unique IP in this range. See `docs/src/notes/network-ip-addressing.md` for the
full IP inventory extracted from configuration files.

## Kubernetes VIPs

Each cluster has a Layer2 VIP for the Kubernetes API endpoint, configured in
`talos/topf/<cluster>/all/20-network-links.yaml.tpl`:

| Cluster | VIP | Purpose |
|---------|-----|---------|
| main | `10.200.15.253` | API server endpoint |
| utility | `10.200.15.251` | API server endpoint |
| test | `10.200.15.252` | API server endpoint |

These are the only IPs that must be configured before bootstrap — if they're wrong,
the API server won't bind and nodes will be unreachable.

## Routing & BGP

Cilium uses BGP to advertise Kubernetes Service IPs to the upstream router.

- **main and utility**: BGP peering with the UniFi UDM-SE
- **test**: L2 LoadBalancer IP announcements (no BGP)

Service IPs are advertised as routes, not as host routes. Pod IPs are reachable
via Cilium's native routing.

### LoadBalancer IPs

| Cluster | Pool | Protocol |
|---------|------|----------|
| main, utility | BGP-announced | Cilium bgppeering |
| test | `192.168.20.0/24` | L2 announcement |

## DNS

### Internal DNS

| Service | Purpose |
|---------|---------|
| CoreDNS | Cluster-internal DNS (in every cluster) |
| external-dns (cloudflare-dns) | Syncs HTTPRoutes → Cloudflare (public DNS) |
| external-dns (unifi-dns) | Syncs HTTPRoutes → UniFi UDM-SE (LAN DNS) |

External-dns creates DNS records for every HTTPRoute that specifies `parentRefs`
with the corresponding gateway. Internal routes are published to the UniFi gateway;
external routes are published to Cloudflare.

### Pod DNS

Pods use `10.43.0.10` (CoreDNS) as their upstream resolver. Services are accessible
at `<service>.<namespace>.svc.cluster.local`.

## Ingress Patterns

HTTPRoutes are defined in `kubernetes/apps/base/` and shared across clusters.
Cluster-specific overrides (subdomain, replicas) use Flux `postBuild.substitute`.

### Gateway attachment

| Gateway | `parentRefs` | Visibility |
|---------|--------------|------------|
| `envoy-internal` | `envoy-internal` namespace `network` | LAN only |
| `envoy-external` | `envoy-external` namespace `network` | Public (via tunnel) |

Apps can attach to one or both gateways. Services that need both internal LAN access
and external exposure (like Grafana) typically use the external gateway with a
SecurityPolicy for auth.

## Secondary Networks

[Multus](https://github.com/k8snetworkplumbingwg/multus-cni) provides secondary pod
networks on main and utility clusters. Used for specific workloads that need to
cross their normal network boundary.
