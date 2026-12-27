---
description: How to scaffold a new application using the Flux Kustomization pattern
---

# Adding an Application

This guide walks through adding a new app to the repository. The short version:

> **Create three files in `kubernetes/apps/base/<namespace>/<app>/`, then add a Flux Kustomization pointer in each cluster overlay.**

## Prerequisites

Before starting, make sure you have:

- The app name and category (namespace)
- The target cluster(s): `main`, `utility`, `test`, or all
- The OCI image URL and tag
- Whether the app needs secrets, persistence, or a public route

## Step 1: Create the base directory

```
kubernetes/apps/base/<namespace>/<app>/
├── helmrelease.yaml
├── kustomization.yaml
└── ocirepository.yaml
```

### `kustomization.yaml`

```yaml
---
# yaml-language-server: $schema=https://json.schemastore.org/kustomization
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
resources:
    - ./helmrelease.yaml
    - ./ocirepository.yaml
```

Add `./externalsecret.yaml` or other resource files only when needed.

### `helmrelease.yaml`

Start from the `app-template` chart:

```yaml
---
# yaml-language-server: $schema=https://raw.githubusercontent.com/bjw-s-labs/helm-charts/main/charts/other/app-template/schemas/helmrelease-helm-v2.schema.json
apiVersion: helm.toolkit.fluxcd.io/v2
kind: HelmRelease
metadata:
    name: <app>
spec:
    chartRef:
        kind: OCIRepository
        name: <app>
    interval: 15m
    dependsOn: []
    values:
        defaultPodOptions:
            securityContext:
                fsGroup: 1000
                fsGroupChangePolicy: OnRootMismatch
                runAsGroup: 1000
                runAsNonRoot: true
                runAsUser: 1000
        controllers:
            <app>:
                containers:
                    app:
                        image:
                            repository: <image-repository>
                            tag: <image-tag>
                        probes:
                            liveness:
                                enabled: true
                            readiness:
                                enabled: true
                        resources:
                            requests:
                                cpu: 10m
                        securityContext:
                            allowPrivilegeEscalation: false
                            capabilities:
                                drop:
                                    - ALL
                            readOnlyRootEnvironment: true
        service:
            app:
                ports:
                    http:
                        port: <port>
```

**Adjustments as needed:**
- Add `env`/`envFrom` for configuration
- Add `persistence` blocks for PVCs
- Add a `route` block for ingress
- Add `components` from `kubernetes/components/` (e.g., `postgres`, `redis`)

### `ocirepository.yaml`

For `app-template` apps:

```yaml
---
# yaml-language-server: $schema=https://k8s-schemas.home-operations.com/source.toolkit.fluxcd.io/ocirepository_v1.json
apiVersion: source.toolkit.fluxcd.io/v1
kind: OCIRepository
metadata:
    name: <app>
spec:
    interval: 5m
    layerSelector:
        mediaType: application/vnd.cncf.helm.chart.content.v1.tar+gzip
        operation: copy
    ref:
        tag: <app-template-tag>  # check a neighbour app for the current tag
    url: oci://ghcr.io/bjw-s-labs/helm/app-template
```

For a non-`app-template` chart, set `url` and `ref.tag` to the chart's actual OCI source.

**Important:** `spec.chartRef.name` in the HelmRelease **must match** `metadata.name` in this file.

### `externalsecret.yaml` (optional)

If the app needs secrets:

```yaml
---
# yaml-language-server: $schema=https://k8s-schemas.home-operations.com/external-secrets.io/externalsecret_v1.json
apiVersion: external-secrets.io/v1
kind: ExternalSecret
metadata:
    name: <app>
spec:
    refreshInterval: 5m
    secretStoreRef:
        kind: ClusterSecretStore
        name: onepassword
    target:
        name: <app>
    data:
        - secretKey: <key-in-k8s>
          remoteRef:
              key: <1password-secret-path>
              property: <property>
```

Add the secrets to 1Password first, then reference them here.

## Step 2: Add the Flux Kustomization

For each target cluster, create:

`kubernetes/apps/<cluster>/<namespace>/<app>.yaml`

```yaml
---
# yaml-language-server: $schema=https://k8s-schemas.home-operations.com/kustomize.toolkit.fluxcd.io/kustomization_v1.json
apiVersion: kustomize.toolkit.fluxcd.io/v1
kind: Kustomization
metadata:
    name: &app <app>
spec:
    interval: 1h
    path: ./kubernetes/apps/base/<namespace>/<app>
    postBuild:
        substitute:
            APP: *app
    prune: true
    sourceRef:
        kind: GitRepository
        name: flux-system
        namespace: flux-system
    wait: false
```

Only add `dependsOn` or `components` if the app needs them — otherwise keep it minimal.

## Step 3: Register in the overlay

Add the new app to the cluster overlay's kustomization:

`kubernetes/apps/<cluster>/<namespace>/kustomization.yaml`

Add the line under `resources:`:

```yaml
resources:
    - ./<app>.yaml
```

Keep the resource list alphabetized.

## Step 4: Verify

Before pushing, check:

1. Base app directory has `helmrelease.yaml`, `kustomization.yaml`, `ocirepository.yaml`
2. Every target cluster has an overlay `kustomization.yaml` pointing to the base
3. Every cluster overlay lists `./<app>.yaml` in its `resources:`
4. The `helmrelease.yaml` `chartRef.name` matches the `ocirepository.yaml` `metadata.name`
5. No plaintext secrets were introduced

## Adding ingress (HTTPRoute)

If the app needs a public or internal route, create `kubernetes/apps/base/<namespace>/<app>/httproute.yaml`:

```yaml
---
apiVersion: gateway.networking.k8s.io/v1
kind: HTTPRoute
metadata:
    name: <app>
    annotations:
        external-dns.kubernetes.io/controller: "none"
spec:
    parentRefs:
        - name: envoy-external
          namespace: network
          sectionName: https
    hostnames:
        - <app>.davidstewen.com
    rules:
        - backendRefs:
              - name: <app>-app
                port: 80
```

Use `envoy-internal` for private-only access, `envoy-external` for public.

## Quick reference: common patterns

| Need | Add to |
|------|--------|
| Database connection | `env`/`envFrom` + `components/postgres` |
| Redis/cache | `env`/`envFrom` + `components/redis` |
| Persistent storage | `persistence` block in `values` |
| Custom config | `configMap` manifest + `volumeMount` |
| Cron job | `cronjob` controller |
| Multiple containers | Multiple entries under `controllers` |

## See also

- Full skill: `.agents/skills/add-app/SKILL.md`
- [Architecture → Adding a New Application](../src/architecture.md#adding-a-new-application)
- [Runbooks → Validation](../runbooks/index.md#validation)
