---
description: Glossary of acronyms and terms used throughout the infrastructure documentation
---

# Glossary

## Networking

| Term | Definition |
|------|------------|
| ASW | Access switch — provides endpoint connectivity for a network segment |
| BGP | Border Gateway Protocol — routing protocol used by Cilium to announce Kubernetes service IPs |
| DNS | Domain Name System — resolves hostnames to IP addresses |
| L2 | Layer 2 — Ethernet switching; used for test cluster LoadBalancer IP announcements |
| LoadBalancer | A Kubernetes Service type that provisions an external IP; here achieved via Cilium BGP or L2 |
| MTU | Maximum Transmission Unit; 9000 for jumbo frames on internal networks |
| PVC | Persistent Volume Claim — Kubernetes request for storage |
| RoCE | RDMA over Converged Ethernet — GPU fabric communication on DGX Sparks |
| VLAN | Virtual LAN — logical network segmentation on a shared switch |
| VIP | Virtual IP — Layer 2 VIP for Talos API endpoints |

## Compute

| Term | Definition |
|------|------------|
| BMC | Baseboard Management Controller — out-of-band management processor |
| CM4 | Raspberry Pi Compute Module 4 — used on utility and test clusters |
| DGX Spark | NVIDIA's compact ARM64 AI workstation with a GB10 (Grace Blackwell) SoC |
| IPMI | Intelligent Platform Management Interface — standard for out-of-band server management |
| MS-01 | Main server platform used on the main cluster |
| NUC | Intel NUC compact computer — used as worker nodes on main cluster |

## Kubernetes & GitOps

| Term | Definition |
|------|------------|
| Cilium | eBPF-based CNI plugin for Kubernetes networking and security |
| Ceph | Distributed storage system providing block (RBD), filesystem (CephFS), and object storage |
| Envoy Gateway | Kubernetes Gateway API implementation for L7 ingress |
| Flux | GitOps toolkit that keeps Kubernetes clusters in sync with Git repositories |
| HelmRelease | Flux CRD that declares a Helm chart deployment and its values |
| Kustomization | Flux CRD that applies a set of Kubernetes manifests from a Git path |
| Multus | CNI plugin for attaching multiple network interfaces to pods |
| RBD | RADOS Block Device — Ceph's block storage interface, used for Kubernetes PVCs |
| cloudflare-tunnel | Cloudflare tunnel service for exposing internal services via Cloudflare edge |
| Talos Linux | Immutable, API-driven Linux distribution purpose-built for Kubernetes |

## Secrets & Auth

| Term | Definition |
|------|------------|
| cert-manager | Kubernetes add-on for TLS certificate automation |
| external-secrets | Kubernetes operator that syncs secrets from external providers |
| 1Password | Secret management platform; sources secrets via 1Password Connect |
| HTTPRoute | Kubernetes Gateway API resource for L7 routing rules |
| SecurityPolicy | Envoy Gateway CRD for auth policies on Gateway routes |

## Storage

| Term | Definition |
|------|------------|
| CSI | Container Storage Interface — Kubernetes standard for storage drivers |
| OSD | Object Storage Daemon — a Ceph process managing a single storage device |
| NFS | Network File System — used for backup targets and NAS exports |

## Power

| Term | Definition |
|------|------------|
| PDU | Power Distribution Unit — distributes mains power to rack equipment |
| UPS | Uninterruptible Power Supply — battery backup for clean shutdowns during power loss |
