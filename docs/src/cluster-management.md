---
description: Cluster management — Flux GitOps, Renovate, tuppr, konflate, and the deployment lifecycle
---

# Cluster Management

This covers the three non-application systems that run on **every**
cluster: Flux, Renovate, and tuppr. They are managed the same way across
clusters — HelmRelease in `kube-tools/`, `renovate/`, or `flux-system/`
followed by a per-cluster Kustomization reference.

## Flux (GitOps Engine)

Flux reconciles the desired state of the cluster with what actually
exists. It does this by watching git and applying the resulting
Kubernetes resources.

### Top-Down Hierarchy

Flux uses a **Kustomization tree** that flows top-down from cluster
definitions down to individual apps. Each level depends on the one
above it.

```
kubernetes/clusters/<CLUSTER>/
├── flux-instance.yaml          # GitRepository → FluxInstance → controllers
├── app.yaml                    # cluster-apps Kustomization → apps/main|utility|test
│
kubernetes/apps/<CLUSTER>/
├── <namespace>/<app>.yaml      # namespace-scoped Kustomization
│
kubernetes/apps/base/
├── <component>/                # shared base HelmRelease + Kustomization
├── <namespace>/                # shared base app config
```

**Main cluster:** `app.yaml` targets `kubernetes/apps/main` and applies
all apps in the main cluster. It includes patches that set defaults for
all Kustomizations in the tree (HelmRelease timeout, CRD strategy,
remediation settings).

**Utility cluster:** `app.yaml` targets `kubernetes/apps/utility`.

**Test cluster:** `app.yaml` targets `kubernetes/apps/test`.

### FluxInstance

FluxInstance is a custom resource that installs and configures the Flux
controllers (source-controller, kustomize-controller, helm-controller,
notification-controller). It runs in the `flux-system` namespace.

**Sync configuration** (`kubernetes/clusters/main/flux-instance/helmrelease.yaml`):
- Sync kind: GitRepository
- URL: `https://github.com/dstewen/talos-home-ops`
- Ref: `refs/heads/main`
- Path: `kubernetes/clusters/main`
- Interval: 15m

**Components:** source-controller, kustomize-controller, helm-controller,
notification-controller, source-watcher

### Cluster-Apps Kustomization

The cluster-apps Kustomization is the top-level entry point that
applies all apps in a cluster. It includes several patches:

1. **HelmRelease defaults** — timeout 15m, crd: CreateReplace,
   remediation retries: 2, `remediateLastFailure: true`
2. **Kustomization defaults** — `deletionPolicy: WaitForTermination`,
   `retryInterval: 2m`
3. **CNPG init patch** — If `components.postgres/cnpg=init` label is
   present on a Kustomization, use plain initdb instead of Barman recovery
4. **Dragonfly patch** — If `components.dragonfly/cluster-mode=non-cluster`
   is set, add `--default_lua_flags=allow-undeclared-keys`
5. **ARC Runner permissions** — For D-CSI, set fsGroup: 123
6. **Snapshot controller** — Enable distributed snapshotting for D-CSI

### Post-Processing Variables

Each cluster has a `cluster-info` ConfigMap in `flux-system` that
provides substitute variables for all Kustomizations:

| Variable | Main | Utility | Test |
|----------|------|---------|------|
| CLUSTER | main | utility | test |
| STORAGECLASS | rook-ceph | local-hostpath | local-hostpath |
| STORAGE_HR | rook-ceph | democratic-csi | democratic-csi |
| STORAGE_NS | rook-ceph | storage | storage |
| SUBDOMAIN_SUFFIX | (empty) | -utility | -test |
| SNAPSHOTCLASS | csi-local-hostpath | csi-local-hostpath | csi-local-hostpath |

The `SUBDOMAIN_SUFFIX` is empty on main because the main cluster
doesn't need a subdomain suffix — all services go directly under
`<service>.davidstewen.com`.

### Wait Chain

The FluxInstance waits for `flux-operator`. The `cluster-apps`
Kustomization has `wait: true`, meaning it waits for all children
to be healthy before completing.

### Why Flux

Flux was chosen over ArgoCD for two reasons:

1. **Declarative GitOps.** Flux is fully declarative — the cluster
   state is the single source of truth. ArgoCD requires sync direction
   configuration (Git→Cluster or bidirectional).
2. **No extra UI.** ArgoCD's UI is convenient but adds a dependency.
   Flux's CLI and API are sufficient for managing the cluster.

## Renovate

Renovate automates dependency updates across all three clusters. It
runs as a HelmRelease in the `renovate` namespace and watches the
`talos-home-ops` repository for changes.

### Setup

**Operator HelmRelease** (`kubernetes/apps/base/renovate/renovate-operator/`):
- Fullname: `renovate-operator`
- Route: `renovate.davidstewen.com` (internal Gateway)
- Webhook: enabled for GitHub integration

**Local presets** (`.renovate/`):
- `autoMerge.json5` — automerge settings (patch/minor only)
- `packageRules.json5` — package-specific rules
- `groups.json5` — group related updates
- `customManagers.json5` — custom update rules
- `talosFactory.json5` — Talos-specific rules

### How Renovate Works

1. Renovate scans the `talos-home-ops` repository
2. It identifies all package managers (Helm, Docker, pip, npm, etc.)
3. For each dependency, it checks if an update is available
4. If a matching `packageRule` exists, it creates a PR
5. PRs with matching criteria (patch/minor) are automerged

### Renovate vs. Manual Updates

Renovate handles:
- ✅ Helm chart versions
- ✅ Container image versions
- ✅ Python dependencies
- ✅ Node.js dependencies

Renovate does NOT handle:
- ❌ Talos version updates (these are too complex for automatic updates)
- ❌ Kubernetes version updates (major/minor)
- ❌ Custom config changes that require review

For these, we create manual PRs with the `infra/` prefix.

### Renovate Presets

The `.renovate/` directory contains local presets that extend the base
Renovate configuration. These presets are applied to all Renovate
runs and provide cluster-specific behavior.

## tuppr (Automated Upgrades)

tuppr is an automated upgrade tool that manages cluster upgrades across
all three clusters. It runs as a HelmRelease in the `kube-tools`
namespace.

### Configuration

**HelmRelease** (`kubernetes/apps/base/kube-tools/tuppr/`):
- Monitoring: ServiceMonitor, PrometheusRule, Grafana dashboards
- Replica count: 1 (controlled by Kustomize `${REPLICAS}`)

### Upgrade Policies

Each cluster has its own upgrade policy defined in the tuppr HelmRelease
values. The policy defines which Talos/Kubernetes versions to target and
when to perform upgrades.

### Upgrade Process

1. tuppr detects available upgrades
2. It creates a PR with the upgrade changes
3. The user reviews and approves the PR
4. After merge, Flux reconciles the new state
5. Nodes are upgraded in a rolling fashion

## konflate (AI Code Review)

konflate provides AI-powered code review for pull requests. It runs as
a HelmRelease in the `flux-system` namespace and posts review comments
on PRs automatically.

### Configuration

konflate is deployed in all three clusters:
- Main: `kubernetes/apps/main/flux-system/konflate.yaml`
- Utility: `kubernetes/apps/utility/flux-system/konflate.yaml`
- Test: `kubernetes/apps/test/flux-system/konflate.yaml`

### How konflate Works

1. konflate monitors the `talos-home-ops` repository for new PRs
2. When a PR is opened or updated, konflate runs AI analysis
3. konflate posts review comments on the PR
4. The human reviewer uses these comments as context for their review

## GitOps Flow

The complete flow from code to deployed state:

```
Developer → Pushes to git → GitHub webhook → Renovate PR (if applicable)
                                           → konflate review
                                           → Human reviews + approves
                                           → PR merged
                                           → FluxInstance detects change
                                           → FluxInstance syncs
                                           → cluster-apps applies
                                           → apps are deployed
```

### Key Points

1. **Git is the source of truth.** Everything flows from git. There
   is no manual kubectl apply — all changes go through git.
2. **Flux is the reconciler.** It watches git and applies changes to
   the cluster. It does not modify git — it only reads it.
3. **Renovate is the updater.** It creates PRs to update dependencies.
   It does not directly modify the cluster.
4. **konflate is the reviewer.** It provides AI context for human
   reviewers. It does not deploy or modify anything.

## References

- [MIGRATION_PLAN.md](../../MIGRATION_PLAN.md) — multi-cluster migration plan
- [app.yaml](../../kubernetes/clusters/main/app.yaml) — top-level cluster-apps Kustomization with patches
- [cluster-info.yaml](../../kubernetes/clusters/main/cluster-info.yaml) — substitute variables for main cluster
