---
description: Repeatable operational procedures for cluster maintenance and recovery
---

# Runbooks

Operational procedures performed regularly or during incidents. All commands use
the `justfile` recipes (not Taskfile).

## Cluster Bootstrap

Bootstrapping a new Talos cluster end-to-end:

```bash
just bootstrap <cluster>
```

This runs the full sequence in `justfile`:

### Step 1: Apply Talos config

```bash
just nodes <cluster>
```

- Renders machine configs from `talos/topf/<cluster>/topf.yaml` via `topf`
- Applies rendered configs to each node via `talosctl apply-config`
- Skips nodes that already have a Talos config (no-op)

### Step 2: Bootstrap Kubernetes

```bash
just k8s <cluster>
```

- Runs `talosctl bootstrap` on a controller node
- Retries until "AlreadyExists" (idempotent)

### Step 3: Fetch kubeconfig

```bash
just kubeconfig <cluster>
```

- Fetches kubeconfig from a controller node
- Outputs to `kubernetes/clusters/<cluster>/kubeconfig`
- Uses `--force-context-name <cluster>` for context naming

### Step 4: Apply base manifests

```bash
just base <cluster>
```

- Waits for nodes to register
- Applies namespaces, secrets (rendered with `minijinja-cli` + `op inject`), and CRDs
- Deployes the `FluxInstance` to take over GitOps

### Step 5: Sync apps

```bash
just apps <cluster>
```

- Runs `helmfile` to sync base apps and all application manifests
- Uses `kubernetes/clusters/<cluster>/helmfile.yaml` as the source of truth

## Cluster Operations

### Talos Operations

| Command | Description |
|---------|-------------|
| `just nodes <cluster>` | Apply Talos config to all nodes in a cluster |
| `just talos:upgrade <cluster> <version>` | Upgrade Talos version |
| `just k8s:upgrade <cluster> <version>` | Upgrade Kubernetes version |

### Flux Operations

| Command | Description |
|---------|---------|
| `just flux:reconcile <cluster>` | Force Flux reconciliation for a cluster |
| `just hr:restart <cluster>` | Restart failed HelmReleases |

### Secret Operations

| Command | Description |
|---------|---------|
| `just op:push` | Sync kubeconfig/talosconfig with 1Password |
| `just op:pull` | Pull secrets from 1Password |

## Validation

Always validate locally before pushing:

```bash
# Test all Kustomizations and HelmReleases for a cluster
just test all --path ./kubernetes/clusters/<cluster>

# Diff changes against main
just diff all --path ./kubernetes/clusters/<cluster> --base origin/main
```

## Troubleshooting

| Problem | Check |
|---------|-------|
| App not deployed | `flux get kustomizations -n <namespace>` |
| Pod stuck | `kubectl describe pod <pod> -n <namespace>` |
| HelmRelease failed | `kubectl describe helmrelease <release> -n <namespace>` |
| Networking issues | `cilium status`, `cilium endpoint list` |
| DNS resolution | `nslookup <service> <namespace>.svc.cluster.local` |
| Talos config mismatch | `talosctl --nodes <ip> get machineconfig` |

## Upgrade Checklist

When upgrading Talos or Kubernetes:

1. Check upstream docs for breaking changes
2. Test on the test cluster first
3. Upgrade utility next (lowest risk)
4. Upgrade main cluster last (production workloads)
5. Verify all pods are running
6. Check Flux reconciliation status

## Backup Recovery

### PVC backup verification

```bash
kubectl -n <namespace> get replicationsource <app> \
  -o jsonpath='{.status.lastSyncTime} {.status.latestMoverStatus.result}{"\n"}'
```

### Restore from backup

See [Fairy Backups](../storage/index.md) for the full restore runbook (VolSync rsync-tls + ZFS).
