---
description: Home Operations infrastructure documentation — clusters, networking, storage, and operational runbooks
---

# Infra Docs

Documentation for a home Kubernetes infrastructure built around
[Talos Linux](https://www.talos.dev/) on bare metal, with [Flux](https://fluxcd.io/) for GitOps delivery
and [Ceph](https://ceph.io/) for distributed storage. Everything is declared in a
single Git repository — Kubernetes manifests, Talos machine configs, and the
docs you're reading now.

## Clusters

| Cluster | Purpose | Nodes |
|---------|---------|-------|
| **main** | Production workloads | 3x MS-01 (Intel Xeon D) + 1x Bosgame M5 (i9-13900H) + 2x DGX Spark |
| **utility** | Low-power services | 3x Raspberry Pi CM4 blades |
| **test** | Testing changes | 1x Raspberry Pi CM4 blade |

## Topics

- [Reference](reference/) — naming conventions, glossary, inventory policy
- [Networking](networking/) — network design, BGP, DNS, routing
- [Runbooks](runbooks/) — operational procedures for maintenance and recovery
- [Compute](compute/) — node specifications and configuration
- [Storage](storage/) — Ceph, TrueNAS, and backup architecture

## Sites

- [Fairy](sites/fairy/) — primary cluster site documentation

## Private boundary

This repository contains **public** documentation describing design patterns,
conventions, and procedures. **Private** operational data includes:

- Current device inventory (hardware models, serial numbers, rack positions)
- Network addressing plans and switch port assignments
- Credentials, certificates, and secrets configuration
- Physical topology and wiring diagrams

Private data is maintained in a separate private repository. See
[Naming Conventions](reference/naming-conventions.md) and
[Device Inventory](reference/inventory.md) for the public-facing policies.
