---
description: Cluster management — Flux GitOps, Renovate, Tuppr upgrades, and Talos configuration
---

# Cluster Management

The three clusters are managed as a GitOps monorepo with Flux for
Kubernetes resource delivery, Renovate for dependency updates, and
Talos for node-level configuration. All changes follow the same
pattern: edit in git → Flux reconciles → verify.

## Repository Structure

```
talos-home-ops/
├── kubernetes/
│   ├── apps/
│   │   ├── base/          # Shared application definitions (HelmReleases)
│   │   ├── main/          # Main cluster overlays (namespace + kustomization)
│   │   ├── utility/       # Utility cluster overlays
│   │   └── test/          # Test cluster overlays
│   ├── clusters/          # Flux cluster definitions
│   └── components/        # Reusable K8s components
├── talos/
│   └── topf/              # Topf (Talos OpenTelemetry) machine configs
│       ├── main/
│       ├── utility/
│       └── test/
├── hack/                  # Operational scripts
└── .justfiles/            # Justfile recipes for common operations
```

## Flux (GitOps Delivery)

Flux delivers Kubernetes resources from git to cluster. It is deployed
via the `flux-operator` HelmRelease in each cluster's `flux-system`
namespace.

### Flux Architecture

```
Git (talos-home-ops repo)
  → GitRepository (Flux watches git branch)
    → Kustomization (Flux applies manifests)
      → HelmRelease (Flux deploys Helm charts)
        → Deployment/Service/Ingress (Kubernetes objects)
```

**Key Flux components:**

1. **GitRepository:** Watches the git repository for changes. When
   the git commit SHA changes, Flux triggers reconciliation.

2. **Kustomization:** Applies Kustomize overlays to produce the
   final Kubernetes manifests. It references a GitRepository and
   a path within the repository.

3. **HelmRelease:** Deploys a Helm chart with custom values. It
   references a HelmChart (OCI registry or Helm repository) and
   values overrides.

4. **HelmChart:** Defines the chart source (OCI registry, Helm
   repository, or local chart).

### Cluster Delivery

Each cluster has its own Flux delivery pipeline:

| Cluster | Flux Kustomization | Git Path |
|---------|-------------------|----------|
| main | `kubernetes/clusters/main` | `kubernetes/clusters/main` |
| utility | `kubernetes/clusters/utility` | `kubernetes/clusters/utility` |
| test | `kubernetes/clusters/test` | `kubernetes/clusters/test` |

Each Kustomization references the shared base apps and the cluster-specific
overlays. This means:
- Shared apps are defined once in `base/` and deployed to all clusters
- Cluster-specific overrides (namespaces, values) are in the cluster folder
- Adding a new cluster is a matter of creating a new Kustomization +
  Talos configs

### Flux Reconciliation

Flux reconciles on a configurable interval (default: 5 minutes).
After a git push, Flux typically takes 1-2 minutes to detect the
new commit and 2-5 minutes to reconcile all resources.

**Verification:** After a merge, check the Flux Kustomization status:
```bash
kubectl get kustomization -A -o yaml | grep -A5 "status:.*condition"
```

## Renovate (Dependency Updates)

Renovate automatically creates PRs for dependency updates. It handles:

- Helm chart version updates (OCI registries, Helm repositories)
- Container image updates (K8s manifests, HelmRelease images)
- GitHub Actions version updates
- Renovate preset updates (local Renovate config)

### Renovate Configuration

Renovate is configured via a local `.renovate/` directory in the
repository root. This contains preset configurations that extend
the default Renovate behavior.

**Key presets:**
- Helm chart update rules (which charts to update, how often)
- Container image update rules (which registries to scan)
- Branch naming convention (`bot/renovate/<package>-<version>`)
- PR title format: `chore: <package> <version>`

### Renovate PR Pattern

Renovate creates one PR per dependency update. The PR contains:
- Updated version number in the HelmRelease or Kustomization
- Changelog link (if available)
- Automated tests (if configured)

**Branch naming:** `bot/renovate/<package>-<version>`

**PR title:** `chore: <package> <version>`

**Example:** `chore: grafana 11.5.0`

## Tuppr (Talos/Kubernetes Upgrades)

Tuppr is the upgrade orchestration tool. It handles:

- Talos version upgrades (node OS)
- Kubernetes version upgrades (K8s control plane)
- Cluster-wide rollout verification

### Upgrade Flow

```
1. Edit tuppr config (which version to upgrade to)
2. Create a PR with the config change
3. After PR merge, tuppr controller picks up the change
4. tuppr drains nodes one at a time
5. tuppr upgrades Talos version on each node
6. tuppr upgrades Kubernetes version on each node
7. tuppr verifies node health before draining the next node
```

**Rate limiting:** Tuppr upgrades one node at a time. This ensures
that the cluster maintains quorum during control plane upgrades and
doesn't lose availability during worker upgrades.

### Upgrade Prerequisites

Before running Tuppr:
1. **Backups:** Verify all backups are current (Kopiur, CNPG Barman)
2. **Node health:** All nodes should be Ready with no errors
3. **Flux:** Flux should be healthy and reconciling normally
4. **Storage:** Ceph should be healthy with no PG imbalance
5. **External dependencies:** Check upstream release notes for breaking
   changes between the current and target versions

### Upgrade Rollback

If an upgrade fails:
1. **Node stays at previous version.** Tuppr does not roll back automatically.
   The failed node needs manual intervention to revert.
2. **Kubernetes stays at previous version.** The apiserver does not downgrade
   automatically. Manual intervention is required.
3. **Ceph stays at previous version.** Storage cluster state is preserved.
   Rolling back Ceph requires operator commands.

## Talos Configuration (topf)

Talos machine configs are managed via **topf** (Talos OpenTelemetry
Framework). It renders Talos machine configs from templates defined
in `talos/topf/<cluster>/`.

### topf Structure

```
talos/topf/<cluster>/
├── topf.yaml              # Cluster-wide configuration
├── schematics/            # Node-type-specific configurations
│   ├── main/              # MS-01 (Intel Xeon D)
│   ├── spark/             # DGX Spark (GB10 Blackwell)
│   └── blade/             # Raspberry Pi CM4
├── machine-configs/       # Rendered Talos machine configs
└── secrets-provider.sh    # ExternalSecrets key provider script
```

### Schematics

Each hardware type has its own schematic:
- **main:** MS-01 nodes with Intel Arc iGPU
- **spark:** DGX Spark nodes with NVIDIA Blackwell
- **blade:** CM4 compute blades (utility/test clusters)

Schematics define:
- Kernel arguments (e.g., `arm64.nobti` for Spark)
- Network interfaces (management IP, fabric ports)
- Storage configuration (NVMe, SD card, etc.)
- Node labels (for GPU discovery, chassis assignment)

### Machine Config Rendering

The topf framework renders machine configs from templates. The rendered
configs are written to `talos/topf/<cluster>/machine-configs/` and
committed to git. This ensures that:
1. Machine configs are versioned and reviewable
2. Git history shows when and why configs changed
3. Rolling back a bad config is just `git revert`

## Secrets Management

Secrets are managed via **ExternalSecrets** with the 1Password Connect
provider. SOPS + Age is no longer used — all secrets are now in 1Password.

### ExternalSecrets Architecture

```
1Password Connect (running in cluster)
  → ExternalSecret controller (watching ExternalSecret CRDs)
    → K8s Secret (mounted into workloads)
```

**Key components:**
1. **1Password Connect:** Runs as a pod in the `external-secrets`
   namespace. It exposes a gRPC/REST API to 1Password.
2. **ExternalSecret CRD:** Defines which 1Password secret to fetch
   and where to store it (K8s Secret name/namespace).
3. **K8s Secret:** The actual secret data, created by the ExternalSecret
   controller. Mounted into workloads via volume or env var.

### Secret Rotation

Secret rotation is handled by 1Password. When a secret is rotated:
1. The new value is written to 1Password
2. ExternalSecret controller detects the change
3. K8s Secret is updated
4. Workloads are restarted (if configured with `restartPolicy`)

**Note:** Not all workloads need to restart on secret changes. Only
workloads that read secrets at startup (not on every request) need
a restart. For example:
- Database credentials: need restart (connection strings are set at startup)
- TLS certificates: need restart (certs are mounted as files, some apps
  don't watch for file changes)
- API keys: may not need restart (some apps check keys on every request)

## Change Management

### Commit Pattern

All changes follow the same pattern:
1. Create a branch from `main`: `git checkout main && git pull && git checkout -b bot/<change-description>`
2. Make changes to git
3. Commit with descriptive message
4. Push to `origin`
5. Create PR targeting `main`
6. Wait for PR merge

**After merge:** Delete the PR branch (or let GitHub auto-delete).

### Rollback Pattern

If a merge breaks the cluster:
1. Identify the breaking commit: `git log --oneline main`
2. Create a revert PR: `git revert <commit>`
3. Follow the same commit → push → PR → merge flow
4. Verify cluster health after revert

### Emergency Pattern

If the cluster is unresponsive and git operations are not possible:
1. SSH to a control plane node
2. Apply manifests directly with `kubectl` (bypassing Flux)
3. Document the emergency change in git after recovery

This is the nuclear option. Emergency changes should be converted to
proper git changes as soon as possible.

## References

- [Flux documentation](https://fluxcd.io/)
- [Renovate documentation](https://docs.renovatebot.com/)
- [Talos documentation](https://www.talos.dev/)
- [Topf documentation](https://github.com/frecklelabs/topf)
- [ExternalSecrets documentation](https://external-secrets.io/)
