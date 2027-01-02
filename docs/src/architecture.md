# Architecture

## High-Level Overview

This repository is a **Home Operations monorepo** managing 3 Kubernetes clusters via GitOps:

| Cluster   | Purpose                                        | Hardware                                                                      |
| --------- | ---------------------------------------------- | ----------------------------------------------------------------------------- |
| `main`    | Production workloads + hyper-converged storage | 3x MS-01 + 1x Bosgame M5 (i9-13900H x3, Ryzen AI Max+ 395 x1, 128GB RAM each) |
| `utility` | Low-power services                             | 3 x Raspberry Pi CM4 blades                                                    |
| `test`    | Testing changes                                | 1 x Raspberry Pi CM4 blade                                               |

---

## GitOps Flow

```
Git Repository → Flux (GitOps Operator) → Kubernetes Clusters
```

1. **Code pushed** to GitHub
2. **Renovate** scans for dependency updates, creates PRs
3. **PRs merged** to main branch
4. **Flux** detects changes via Git source
5. **Flux** applies `kubernetes/apps/${cluster}`: one Flux `Kustomization` per app, each pointing at `kubernetes/apps/base/<namespace>/<app>`
6. **Flux** applies `HelmRelease` and other resources to the cluster

### Directory Structure (Apps)

```
kubernetes/apps/
├── base/           # Common app configs (shared across clusters)
├── main/           # Main cluster overlay
├── utility/        # Utility cluster overlay
└── test/           # Test cluster overlay
```

Each namespace directory in a cluster overlay (`kubernetes/apps/<cluster>/<namespace>/`) has a `kustomization.yaml` that pulls in `kubernetes/components/namespace` and lists one Flux `Kustomization` per app (`<app>.yaml`). Each of those points at `kubernetes/apps/base/<namespace>/<app>/`, which holds the app's `HelmRelease`, its `OCIRepository` (`ocirepository.yaml`) and any other manifests.

### Flux Reconciliation Chain

```
GitRepository flux-system (kubernetes/clusters/<cluster>)
    ↓ (kustomize.toolkit.fluxcd.io)
Kustomization kubernetes/apps/<cluster>/<namespace>/<app>.yaml
    ↓ applies kubernetes/apps/base/<namespace>/<app>/
OCIRepository (source.toolkit.fluxcd.io) ← HelmRelease spec.chartRef
    ↓ (helm.toolkit.fluxcd.io)
Kubernetes Resources (Deployment, Service, etc.)
```

---

## Core Components

### Networking (cilium)

- **cilium** provides eBPF-based CNI networking
- Replaces kube-proxy for service load balancing
- LoadBalancer IPs: Cilium lbipam on all clusters (192.168.20.0/24)
- BGP peering on main (ASN 64514 ↔ 64513, peer 192.168.1.1) and utility (ASN 65002 ↔ 65000, peer 10.200.15.1); L2 announcements on test
- **multus** adds secondary pod networks on main and utility
- Hubble for observability

### Ingress & DNS

```
Internet → Cloudflare → Columbina (OVH VPS, Towonel edge) → Towonel tunnel → envoy-external Gateway
LAN      → Router/Gateway → envoy-internal / envoy-external Gateway

cloudflare-dns (external-dns): envoy-external HTTPRoutes + DNSEndpoints → Cloudflare
```

- **Envoy Gateway** implements the Gateway API for L7 ingress via the `envoy-internal` and `envoy-external` Gateways; there are no `Ingress` objects
- Apps attach an `HTTPRoute` to `envoy-internal` (private) or `envoy-external` (public)
- **towonel-operator** creates the cluster's Towonel tunnel and routes `envoy-external` traffic through it
- **unifi-dns** external-dns webhook is deployed (`kubernetes/apps/base/network/unifi-dns/`) but not used for DNS
- **UniFi Network Controller** — HelmRelease at `kubernetes/apps/base/network/unifi/` with Flux Kustomization at `utility/network/unifi.yaml`, both currently commented out. The current controller runs as a Home Assistant addon on a Raspberry Pi 4 at `192.168.10.22:8443` (Wi-Fi/network management only). Planned migration to in-cluster deployment on the utility cluster. DNS will stay with Pi-hole (currently `192.168.10.195`, planned in-cluster instance on utility).

### Secrets Management

```
1Password → external-secrets → Kubernetes Secrets
                   ↑
            1Password Connect (onepassword-connect)
```

- **external-secrets** fetches secrets from 1Password via Connect
- No encrypted secrets live in Git: Talos machine configs hold `op://` references resolved with `op inject`, and bootstrap secrets come from `bootstrap/kustomize/secrets.yaml.tpl` the same way
- **cert-manager** handles automatic TLS certificates

### Storage

- **Rook/Ceph** provides distributed block storage (RBD) on main
- **openebs** (main) and **democratic-csi** (utility, test) provide the `local-hostpath` storage class
- **kopiur** backs up PVCs with Kopia into a filesystem repository on an NFS share from Synology DS918+
- **spegel** provides a local OCI image mirror on main
- Synology DS918+ serves NFS/SMB shares on 192.168.10.15

### CI/CD

- **flux-operator** manages each cluster's Flux install through a `FluxInstance`
- **actions-runner-controller** runs self-hosted GitHub Actions runners
- **tuppr** runs Talos and Kubernetes upgrades from `TalosUpgrade`/`KubernetesUpgrade` resources
- **tofu-controller** runs OpenTofu from within the utility cluster (IaC)

---

## Network Topology

```
┌─────────────────────────────────────────────────────────────────┐
│                         Internet                                 │
└─────────────────────────┬───────────────────────────────────────┘
                          │
                    ┌─────▼─────┐
                    │ Cloudflare│ (WAF, DNS, R2)
                    └─────┬─────┘
                          │
                    ┌─────▼─────┐
                    │ Columbina │ (OVH VPS, Towonel edge)
                    └─────┬─────┘
                          │ Towonel tunnel (towonel-operator)
          ┌───────────────┼───────────────┐
          │               │               │
    ┌─────▼─────┐   ┌─────▼─────┐   ┌─────▼─────┐
    │   Main    │   │  Utility  │   │   Test    │
    │  Cluster  │   │  Cluster  │   │  Cluster  │
    └─────┬─────┘   └─────┬─────┘   └─────┬─────┘
          │ Cilium lbipam │ Cilium lbipam │ Cilium lbipam
    ┌─────▼───────────────▼───────────────▼─────┐
    │     Router/Gateway (192.168.10.1, .20.1, .15.1)        │
    └──────────────────────────────────────────────────────┘

**Network devices:**
| Device | IP | Purpose |
|--------|-----|---------|
| Router/Gateway | 192.168.10.1, 192.168.20.1, 10.200.15.1 | Default gateway for all subnets |
| Pi-hole (DNS) | 192.168.10.195 | Internal DNS, ad blocking — stays as DNS server |
| UniFi Controller | 192.168.10.22:8443 | Network controller (HA addon on Pi 4) — Wi-Fi management only |
| NAS (Synology DS918+) | 192.168.10.15 | NFS share for backups
```

---

## Cluster Bootstrap

`task bootstrap:cluster CLUSTER=<cluster>` runs the whole sequence (`.taskfiles/bootstrap/Taskfile.yaml`):

1. Applies Talos configs to the nodes and bootstraps etcd via `talosctl`
2. Fetches the kubeconfig
3. Applies namespaces and secrets (`bootstrap/kustomize/secrets.yaml.tpl`, rendered with `minijinja-cli` and piped through `op inject`) and the CRDs from `bootstrap/helmfile/crds.yaml`
4. Syncs the core apps in `bootstrap/helmfile/apps.yaml`: cilium, coredns, cert-manager, external-secrets, onepassword-connect, flux-operator and flux-instance
5. The `FluxInstance` syncs `kubernetes/clusters/<cluster>` and Flux takes over

---

## Terraform/OpenTofu

External and infrastructure services managed with OpenTofu:

- `terraform/authentik/` - Identity provider config
- `terraform/garage/` - S3 buckets and keys (R2 clone)
- `terraform/uptimerobot/` - External monitors

tofu-controller on the utility cluster applies these from an OCI artifact published whenever `terraform/` changes on `main`. See [tofu.md](../../terraform/tofu.md) for usage.

---

## Adding a New Application

Follow `.agents/skills/add-app/SKILL.md`. In short:

1. Create `kubernetes/apps/base/<namespace>/<app>/` with `kustomization.yaml`, `helmrelease.yaml` and `ocirepository.yaml`
2. Add a Flux `Kustomization` at `kubernetes/apps/<cluster>/<namespace>/<app>.yaml` pointing at that directory, for each target cluster
3. List `./<app>.yaml` in `kubernetes/apps/<cluster>/<namespace>/kustomization.yaml`
4. Add any secrets to 1Password, reference via `external-secrets`
5. Commit and push - Flux will auto-apply

---

## Key Files

| Path                     | Purpose                       |
| ------------------------ | ----------------------------- |
| `kubernetes/apps/base/`  | Shared app configurations     |
| `kubernetes/clusters/`   | Flux cluster-specific configs |
| `kubernetes/components/` | Reusable k8s components       |
| `talos/`                 | Talos machine configurations  |
| `bootstrap/`             | Bootstrap templates           |
| `hack/`                  | Operational scripts           |
| `terraform/`             | OpenTofu configurations       |
| `.taskfiles/`            | Task (taskfile.dev) commands  |
| `.agents/`               | AI instructions and skills    |
| `docs/`                  | Documentation                 |
