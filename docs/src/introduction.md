---
description: Home Operations monorepo documentation — Talos Linux, Flux GitOps, and Kubernetes infrastructure
---

# Introduction

This repository documents a home Kubernetes infrastructure running **Talos Linux** on bare metal, with **Flux** for GitOps delivery and **Rook/Ceph** for hyper-converged storage.

## What you'll find here

- **Architecture** — how the three clusters connect, the networking stack, and the GitOps flow
- **Reference** — naming conventions, a glossary of terms, and the inventory policy
- **Networking** — BGP peering, dual DNS (Cloudflare + UniFi), Envoy Gateway, and DNS resolution
- **Compute** — node specifications, Talos machine configs, and hardware notes
- **Storage** — Ceph storage classes, Kopia backups, and recovery procedures
- **Runbooks** — repeatable operational procedures for bootstrap, upgrades, and recovery
- **Guides** — step-by-step walkthroughs for common tasks
- **Site docs** — physical cluster layout and power/cooling notes for the Fairy site

## Not covered here

This is **my** setup. It is not a template you can copy-paste and expect to work out of the box. Some choices are opinionated:

- 1Password for secrets (not HashiCorp Vault, AWS Secrets Manager, or Sealed Secrets)
- Talos Linux as the OS (not Ubuntu, Debian, or Fedora)
- Envoy Gateway with the Gateway API (not NGINX Ingress or Traefik)
- `justfile` over Taskfiles for local tooling

## Related projects

These docs are heavily inspired by:

- [onedr0p/home-ops](https://github.com/onedr0p/home-ops/) — the Flux/Kustomize pattern
- [frecklelabs/k8s](https://github.com/frecklelabs/k8s/) — the topf bootstrap architecture
- [bjw-s/helm-charts](https://github.com/bjw-s-labs/helm-charts) — the `app-template` chart

## Quick navigation

| You want to… | Go to… |
|--------------|--------|
| Understand the overall setup | [Architecture](architecture.md) |
| Add a new application | [Guides → Adding an Application](../guides/adding-an-application.md) |
| Follow a bootstrap procedure | [Runbooks → Bootstrap](../runbooks/index.md) |
| Look up a term or convention | [Reference → Naming Conventions](../reference/naming-conventions.md) |
| Find hardware details | [Reference → Device Inventory](../reference/inventory.md) |
| Plan a cluster upgrade | [Runbooks → Upgrade Checklist](../runbooks/index.md#upgrade-checklist) |
| Read about network design | [Networking](../networking/index.md) |
| Learn about backups and restore | [Storage](../storage/index.md) |
