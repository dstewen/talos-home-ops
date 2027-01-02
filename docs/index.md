---
description: Home Operations infrastructure documentation — clusters, networking, storage, and operational runbooks
---

# Infra Docs

Documentation for a home Kubernetes infrastructure built around
[Talos Linux](https://www.talos.dev/) on bare metal, with [Flux](https://fluxcd.io/) for GitOps delivery
and [Rook/Ceph](https://rook.io/) for hyper-converged storage. Everything is declared in a
single Git repository — Kubernetes manifests, Talos machine configs, and the
docs you're reading now.

## Clusters

| Cluster | Purpose | Nodes |
|---------|---------|-------|
| **main** | Production workloads | 3x MS-01 (Intel Xeon D) + 1x Bosgame M5 (i9-13900H) + 2x DGX Spark (GB10 Blackwell) |
| **utility** | Low-power services | 3x Raspberry Pi CM4 blades |
| **test** | Testing changes | 1x Raspberry Pi CM4 blade |

## Topics

- [Source Documentation](src/) — deep dives into architecture, networking, backups, and cluster management
- [Reference](reference/) — naming conventions, glossary, inventory policy
- [Networking](networking/) — network design, BGP, DNS, routing
- [Runbooks](runbooks/) — operational procedures for maintenance and recovery
- [Compute](compute/) — node specifications and configuration
- [Storage](storage/) — Ceph, TrueNAS, and backup architecture
- [Guides](guides/) — step-by-step walkthroughs for common tasks

## Deep documentation

The [Source Documentation](src/) section contains detailed, rwlove-style documentation with:

- **Why decisions were made** — trade-offs, alternatives considered, migration history
- **Measured data** — performance numbers, capacity planning, benchmark results
- **PR references** — links to the specific pull requests that implemented changes
- **Mermaid diagrams** — architecture flows and dependency graphs
- **Comparison tables** — when multiple approaches were considered

### What's covered in detail

| Topic | Doc | Covers |
|---|---|---|
| AI/LLM | [AI Architecture](src/ai_architecture.md) | LiteLLM proxy, llmkube, GPU pools, model routing, subscriptions |
| Backups | [Kopiur Backup Chain](src/kopiur_backup_chain.md) | Kopia/NFS backup chain, retention policies, restore procedures |
| Networking | [Network Design](src/network_design.md) | Cilium eBPF, Envoy Gateway, dual external-dns, multi-cluster DNS |
| Management | [Cluster Management](src/cluster_management.md) | Flux, Renovate, tuppr upgrades, ARC runners |
| Talos | [Talos Configuration](src/talos_configuration.md) | topf templates, 1Password secrets, schematics, hardware configs |
| DR | [Disaster Recovery](src/disaster_recovery.md) | Failure modes, recovery procedures, RTO/RPO targets |
| Bootstrap | [Bootstrap Procedure](src/bootstrap_procedure.md) | Full wipe-and-rebootstrap from scratch |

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
