---
description: Diagnosing common issues with Flux, pods, networking, and storage
---

# Troubleshooting

When something isn't working, follow the diagnostic tree below. Start from the most likely cause and work down.

## 1. App not deployed

### Check Flux reconciliation

```bash
# List all Flux Kustomizations
flux get kustomizations -n <namespace>

# Describe a specific one
flux describe kustomization <app> -n <namespace>
```

Look for:
- `Ready: False` — Flux is trying to apply but failing
- `RevisionNotFound` — Flux can't find the git revision (check the GitRepository)
- `source not ready` — OCIRepository hasn't synced yet

### Check the HelmRelease

```bash
kubectl get helmrelease <app> -n <namespace>
kubectl describe helmrelease <app> -n <namespace>
```

Common HelmRelease failures:
- **chart not found** — check the OCIRepository URL and tag
- **values validation** — reindent with 2-space tabs (not 4); check `$schema` matches the chart version
- **dependsOn** — the dependency app isn't deployed yet

### Check the pod status

```bash
kubectl get pods -n <namespace> -l app=<app>
kubectl logs <pod> -n <namespace>
```

## 2. Pod stuck in a loop

### Pending

```bash
kubectl describe pod <pod> -n <namespace>
```

Common causes:
- **Not enough resources** — check CPU/memory requests vs node capacity
- **No matching node** — check node selectors, affinity, tolerations
- **PVC not bound** — check storage class and PVC status
- **PullError** — OCIRegistry auth failed; check the `OCIRepository`

### ImagePullBackOff

```bash
kubectl describe pod <pod> -n <namespace> | grep -A5 "ImagePull"
```

Fixes:
- Check `OCIRepository` URL is correct
- Verify the tag exists: `crane ls <registry>/<repo>`
- For ghcr.io, ensure no auth issues

### CrashLoopBackOff

```bash
kubectl logs <pod> -n <namespace> --previous
kubectl describe pod <pod> -n <namespace> | grep -A10 "State:"
```

Common causes:
- **Missing env var** — check the `externalsecret` is ready
- **Config error** — check the configmap and app logs
- **Port conflict** — check the service port matches the container port

## 3. Networking issues

### DNS not resolving

```bash
# Test from inside the cluster
kubectl run -it --rm test-dns --image=alpine --restart=Never -- \
  nslookup <service>.<namespace>.svc.cluster.local

# Check CoreDNS
kubectl logs -l k8s-app=kube-dns -n kube-system --tail=20
```

If CoreDNS is failing:
- Check the CoreDNS pod is running: `kubectl get pods -n kube-system -l k8s-app=kube-dns`
- Check Cilium is healthy: `cilium status`

### Service not reachable

```bash
# Check service exists
kubectl get svc <service> -n <namespace>

# Check endpoints
kubectl get endpoints <service> -n <namespace>

# Check Cilium service mesh
cilium service list
```

### Gateway/Ingress not working

```bash
# Check the Gateway
kubectl get gateway -n network

# Check HTTPRoutes
kubectl get httproute -n <namespace>

# Check the Envoy proxy pods
kubectl get pods -n envoy-system
```

If an HTTPRoute isn't matching:
- Verify the `parentRefs` namespace is `network`
- Check the hostname matches the route
- Ensure the target Gateway exists and is ready

### BGP not peering

```bash
# Check Cilium BGP status
cilium status

# Check BGP peers
cilium bpffeature
```

## 4. Flux sync issues

### HelmRelease stuck on "processing"

```bash
# Check if there's a lock
kubectl get helmrelease <app> -n <namespace> -o json | jq '.status.conditions[] | select(.type=="processing")'
```

**Fix:** Restart the HelmRelease:
```bash
kubectl annotate helmrelease <app> -n <namespace> fluxcd.io/reconcileAt="$(date -u +%Y-%m-%dT%H:%M:%SZ)" --overwrite
```

### Kustomization not progressing

```bash
# Check for stale conditions
flux get kustomization <app> -n <namespace> -o yaml
```

**Fix:** Force reconciliation:
```bash
kubectl annotate kustomization <app> -n <namespace> fluxcd.io/reconcileAt="$(date -u +%Y-%m-%dT%H:%M:%SZ)" --overwrite
```

### GitRepository out of sync

```bash
kubectl get gitrepository -n flux-system
kubectl describe gitrepository flux-system -n flux-system
```

Common issues:
- Invalid remote URL or auth
- Branch name mismatch (check `spec.ref`)
- Network connectivity (check if the node can reach GitHub)

## 5. Secrets not populated

### ExternalSecret not ready

```bash
kubectl get externalsecret <app> -n <namespace>
kubectl describe externalsecret <app> -n <namespace>
```

Look for:
- `SecretStore` not found (check `ClusterSecretStore` name)
- `KeyNotFound` in 1Password
- `OnePassword connect` pod not running

### Secret not injected into pod

```bash
# Check the K8s secret exists
kubectl get secret <app> -n <namespace>

# Check the envFrom reference
kubectl get pod <pod> -n <namespace> -o jsonpath='{.spec.containers[0].envFrom}'
```

## 6. Storage issues

### PVC not binding

```bash
kubectl get pvc -n <namespace>
kubectl describe pvc <pvc> -n <namespace>
```

Common causes:
- Storage class not available (check `StorageClass`)
- No nodes with matching labels (for `openebs-hostpath`)
- Wrong access mode (RWO vs RWX)

### Ceph issues

```bash
kubectl get cephcluster -n rook-ceph
kubectl get cephcluster -n rook-ceph -o jsonpath='{.items[0].status.ceph.health}'
```

## Diagnostic cheat sheet

| Command | What it tells you |
|---------|-------------------|
| `just test all` | Renders all Kustomizations locally |
| `just diff all` | Shows git diff against main |
| `flux get kustomizations` | Flux sync status per app |
| `flux get helmreleases` | Helm release status per app |
| `kubectl get pods -o wide` | Pod scheduling and node info |
| `kubectl get events --sort-by='.lastTimestamp'` | Recent cluster events |
| `cilium status` | CNI health and policy status |
| `cilium endpoints` | Pod network status |
| `kubectl logs -l app=<app>` | App container logs |

## When nothing works

1. Check the [Architecture](../src/architecture.md) docs for the intended flow
2. Compare against a similar working app in the same namespace
3. Run `just test all --path ./kubernetes/clusters/<cluster>` to validate locally
4. Check if the issue is isolated to one cluster or affects all
5. If it's a Flux issue: restart Flux with `just flux:reconcile <cluster>`
6. If it's a Talos issue: check node health with `talosctl get nodes`

## See also

- [Runbooks → Troubleshooting](../runbooks/index.md#troubleshooting)
- [Architecture](../src/architecture.md)
- [Networking](../networking/index.md)
- [Storage](../storage/index.md)
