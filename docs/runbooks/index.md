---
description: Repeatable operational procedures for cluster maintenance and recovery
---

# Runbooks

Operational procedures performed regularly or during incidents.

## Cluster Bootstrap

Bootstrapping a new Talos cluster end-to-end:

```bash
# Bootstrap a cluster (main, utility, or test)
task bootstrap:cluster CLUSTER=<cluster>
```

This runs the full sequence from `.taskfiles/bootstrap/Taskfile.yaml`:

1. Apply Talos machine configs and bootstrap etcd
2. Fetch kubeconfig
3. Apply namespaces, secrets, and CRDs
4. Deploy core apps (Cilium, CoreDNS, cert-manager, external-secrets)
5. Flux takes over from the `FluxInstance`

## Cluster Operations

### Talos Operations

| Task | Description |
|------|-------------|
| `task talos:apply-node CLUSTER=<cluster> NODE=<node>` | Apply Talos config to a node |
| `task talos:upgrade-k8s CLUSTER=<cluster> VERSION=<ver>` | Upgrade Kubernetes |
| `task talos:upgrade-talos CLUSTER=<cluster> VERSION=<ver>` | Upgrade Talos |

### Flux Operations

| Task | Description |
|------|-------------|
| `task kubernetes:reconcile CLUSTER=<cluster>` | Force Flux reconciliation |
| `task kubernetes:hr-restart CLUSTER=<cluster>` | Restart failed HelmReleases |

### Secret Operations

| Task | Description |
|------|-------------|
| `task op:push` | Sync kubeconfig/talosconfig with 1Password |
| `task op:pull` | Pull secrets from 1Password |

## Validation

Always validate locally before pushing:

```bash
# Test all Kustomizations and HelmReleases
flate test all --path ./kubernetes/clusters/<cluster>

# Diff changes against main
flate diff all --path ./kubernetes/clusters/<cluster> --base origin/main
```
