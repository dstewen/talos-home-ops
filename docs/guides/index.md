---
description: One-time setup guides and configuration walkthroughs
---

# Guides

One-time setup procedures and configuration walkthroughs.

## Initial Bootstrap

Setting up a new cluster from bare metal:

1. Install Talos on nodes
2. Apply machine configs and bootstrap etcd
3. Fetch kubeconfig and apply core manifests
4. Let Flux take over

See the [cluster bootstrap runbook](../runbooks/) for detailed steps.

## Adding a New Application

Applications follow the Flux Kustomization pattern:

1. Create app manifests in `kubernetes/apps/base/<namespace>/<app>/`
2. Add a Flux Kustomization pointer in the cluster overlay
3. Reference secrets from 1Password via `external-secrets`
4. Commit and push — Flux applies automatically

See the [add-app skill](../../.agents/skills/add-app/SKILL.md) in the repository.

## Updating Applications

Most updates come through Renovate PRs automatically. Manual updates:

1. Edit the HelmRelease or kustomization
2. Validate locally with `flate`
3. Commit and push
4. Monitor Flux reconciliation

## Troubleshooting

| Problem | Check |
|---------|-------|
| App not deployed | `flux get kustomizations -n <namespace>` |
| Pod stuck | `kubectl describe pod <pod> -n <namespace>` |
| HelmRelease failed | `kubectl describe helmrelease <release> -n <namespace>` |
| Networking issues | `cilium status`, `cilium endpoint list` |
| DNS resolution | `nslookup <service> <namespace>.svc.cluster.local` |
