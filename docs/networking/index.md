---
description: Network architecture and configuration across clusters
---

# Networking

Network architecture and configuration across the home clusters.

- [Cluster Architecture](#cluster-architecture)
- [Network Segments](#network-segments)
- [Routing & BGP](#routing--bgp)
- [DNS](#dns)
- [Ingress](#ingress)

## Cluster Architecture

Each cluster runs [Cilium](https://cilium.io/) as the CNI with eBPF-based
networking, kube-proxy replacement, and network policy enforcement.

### Pod and Service Networks

| CIDR | Purpose |
|------|---------|
| `10.42.0.0/16` | Pod CIDR (Cilium) |
| `10.43.0.0/16` | Service CIDR |

### Node Management Network

| Subnet | Purpose |
|--------|---------|
| `10.200.15.0/24` | Node management network (Talos nodes, infrastructure) |

### Kubernetes VIPs

Each cluster has a Layer2 VIP for the Kubernetes API endpoint:

| Cluster | VIP |
|---------|-----|
| main | `10.200.15.253` |
| utility | `10.200.15.251` |
| test | `10.200.15.252` |

## Network Segments

Networks are segmented by trust level:

| Segment | Subnet | Purpose |
|---------|--------|---------|
| Node management | `10.200.15.0/24` | Talos nodes, switches, infrastructure |
| Data VLAN | `192.168.10.0/24` | Upstream services (NAS, DNS, syslog) |
| Test LB | `192.168.20.0/24` | Envoy Gateway LoadBalancer IPs (test cluster) |

Actual segment names, VLAN IDs, and routing policies are maintained in private
configuration.

## Routing & BGP

Cilium uses BGP to advertise Kubernetes service addresses to the upstream router.

- **main and utility**: BGP peering with the UniFi UDM-SE
- **test**: L2 LoadBalancer IP announcements

BGP advertisements include service IPs but not pod IPs (pods are routed via
Cilium's native routing).

## DNS

DNS is managed by CoreDNS in each cluster with external-dns syncing routes to:

- **Cloudflare** — public DNS records for exposed services
- **UniFi** — internal DNS records for LAN clients

Internal-only services remain unpublished in public DNS.

## Ingress

[Envoy Gateway](https://www.envoyproxy.io/docs/envoy/latest/start/virtual-services/)
implements the Kubernetes Gateway API for L7 ingress. Two gateways serve
different traffic:

| Gateway | Purpose | Exposure |
|---------|---------|----------|
| `envoy-internal` | Private services | LAN only (UDM-SE routed) |
| `envoy-external` | Public services | Via Towonel tunnel → OVH VPS edge |

Apps attach an `HTTPRoute` to one or both gateways. TLS is managed by
cert-manager with Let's Encrypt.
