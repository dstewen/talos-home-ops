---
description: Handling dependency updates, Renovate PRs, and manual configuration changes
---

# Updating Applications

Updates happen through two paths: **Renovate** (automatic) and **manual**.

## Automatic updates (Renovate)

Renovate scans all OCIRepository tags and creates PRs automatically. It runs every 6 hours.

### How it works

1. Renovate finds a new image tag or chart version
2. It creates a PR with the updated `ocirepository.yaml` and/or `helmrelease.yaml`
3. The PR title follows the pattern: `deps: bump <app> to <version>`
4. You review and merge — Flux applies automatically

### Renovation presets

Local Renovate presets live in `.renovate/`. They configure:

- Branch naming
- Commit message format
- Label assignment
- Package rules per-namespace

See `.renovate/*.json` for the current presets.

### When Renovate doesn't trigger

Sometimes Renovate misses updates. Common reasons:

- The OCIRepository doesn't use a version tag (uses `:latest` or no tag)
- The app uses an inline `chartRef` instead of a separate `OCIRepository`
- The chart repo is not on ghcr.io or quay.io

**Fix:** Check that the `OCIRepository` has `ref.tag` set to a versioned tag, not `:latest`.

## Manual updates

For changes that Renovate won't cover (config edits, new env vars, resource changes):

### 1. Make the change

Edit the relevant file in `kubernetes/apps/base/<namespace>/<app>/`.

Common targets:
- `helmrelease.yaml` — add env vars, change resources, add probes
- `externalsecret.yaml` — add/remove secrets
- `configmap.yaml` — app configuration
- `kustomization.yaml` — add/remove resources

### 2. Validate locally

```bash
# Test the Kustomization renders correctly
just test all --path ./kubernetes/clusters/<cluster>

# Diff against main
just diff all --path ./kubernetes/clusters/<cluster> --base origin/main
```

If validation fails, fix the error before committing.

### 3. Commit and push

```bash
git add kubernetes/apps/
git commit -m "feat(<app>): update configuration"
git push
```

Create a PR from the branch targeting `main`.

### 4. Monitor reconciliation

After the PR merges:

```bash
# Check Flux status
flux get kustomizations -n <namespace>
flux get helmreleases -n <namespace>

# Check pod status
kubectl get pods -n <namespace> -l app=<app>
```

## Rolling back

If a deployment goes bad:

```bash
# Roll back the HelmRelease
kubectl -n <namespace> rollout undo deployment/<app>

# Or revert the Git commit and let Flux re-sync
git revert <commit-hash>
git push
```

## Multi-cluster updates

If an update affects multiple clusters:

1. **Test on `test` first** — lowest risk, fewest workloads
2. **Then `utility`** — low-power services, minimal disruption
3. **Finally `main`** — production workloads last

Use `just test all --path ./kubernetes/clusters/<cluster>` for each cluster separately before pushing.

## App-specific upgrade patterns

| App type | How to update |
|----------|---------------|
| `app-template` apps | Renovate bumps the tag; edit `helmrelease.yaml` for config changes |
| Chart versions | Renovate bumps the OCIRepository tag |
| Talos | `just talos:upgrade <cluster> <version>` |
| Kubernetes | `just k8s:upgrade <cluster> <version>` |
| OpenClaw | Manual upgrade via GitHub |

## See also

- [Runbooks → Upgrade Checklist](../runbooks/index.md#upgrade-checklist)
- [Architecture → Flux Reconciliation Chain](../src/architecture.md#flux-reconciliation-chain)
- `.renovate/` — Renovate presets
