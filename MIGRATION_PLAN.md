# Multicluster Migration Plan
## talos-mixed → talos-home-ops

> **Date:** 2026-11-09
> **Last updated:** 2026-12-09 — Multi-cluster architecture implemented
> **Branch:** `main` (all config changes merged)
> **Strategy:** Full wipe-and-rebootstrap of all nodes to validate the new process
> **Architecture:** Subdomain suffix strategy — all clusters share one domain (`davidstewen.com`) with cluster-specific subdomain suffixes
>
> **Cluster domain strategy:**
> - **main:** `appname.davidstewen.com` (no suffix — production workloads)
> - **utility:** `appname-utility.davidstewen.com` (infra, home automation, observability)
> - **test:** `appname-test.davidstewen.com` (experiments, CI)
> - All clusters use a single wildcard certificate `*.davidstewen.com`
> - External-dns Cloudflare + UniFi webhooks write TXT records per cluster (`k8s.<CLUSTER>.%{record_type}-`)
> **IMPORTANT: Prerequisites checked during this session:**
> - `just` must be installed on the management node (run `just --list` to verify)
> - `topf` replaces `talosctl gen` for config rendering — ensure it's installed
> - All Talos secrets are now in 1Password (no SOPS files in git)
> - Secret provider script at `.justfiles/talos/secrets-provider` is wired into all cluster topf.yaml files
> - 3 clusters: **utility**, **main**, **test** (no `infra` cluster — it was consolidated into `utility`)
> - **spark1 MAC confirmed** in `talos/topf/main/topf.yaml`
> - **spark2 pending** — not in target topf.yaml configuration

---

## Pre-Migration Checklist

- [ ] Confirm volsync replication sources are healthy (check `ReplicationSource` resources in apps that use persistent volumes)
- [ ] **Verify spark1 MAC address** in `talos/topf/main/topf.yaml`
- [ ] **spark2** — not in target topf.yaml configuration, pending
- [ ] **Confirm all 1Password Talos items exist** — run `just talos-secrets verify CLUSTER=<cluster>` for each cluster to validate fields
- [ ] **Confirm all 1Password app items exist** — `1password-{utility,main,test}` items with `OP_SESSION_JSON` and `OP_CONNECT_TOKEN` fields
- [ ] Confirm CNPG barman backups are current (check `kubectl --context main get backups.postgresql.cnpg.io -n database -o wide` — should show daily completed backups)
- [ ] Ensure 1Password `kubernetes` vault exists with:
  - `OP_SESSION_JSON` field
  - `OP_CONNECT_TOKEN` field
  - `davidstewen-com-tls` secret (tls.crt, tls.key)
- [ ] Ensure `just` is installed on the management node (minimum version 1.55.1)
- [ ] Ensure `topf` is installed (Postfinance config tool for rendering Talos configs)
- [ ] Ensure `talosctl`, `op`, `kubectl`, `helmfile`, `minijinja-cli` are available
- [ ] Verify serial console / IPMI access to all nodes is working
- [ ] Confirm no one is actively using apps in `talos-mixed` that haven't been backed up

---

## Workload Distribution Matrix

All three clusters share the same domain (`davidstewen.com`) with **cluster-specific subdomain suffixes**:

| App | Namespace | Main Cluster | Utility Cluster | Test Cluster |
|---|---|---|---|---|
| Cilium | kube-system | ✅ | ✅ | ✅ |
| CoreDNS | kube-system | ✅ | ✅ | ✅ |
| Cert-manager | cert-manager | ✅ | ✅ | ✅ |
| External-secrets | external-secrets | ✅ | ✅ | ✅ |
| Envoy Gateway | network | ✅ | ✅ | ✅ |
| Cloudflare DNS | network | ✅ | ✅ | ✅ |
| UniFi DNS | network | ✅ | ✅ | ✅ |
| Rook-Ceph | rook-ceph | ✅ | | |
| Database (CNPG) | database | ✅ | | |
| OpenClaw | llm | ✅ | | |
| LiteLLM | llm | ✅ | | |
| Portainer | self-hosted | ✅ | | |
| Gatus | observability | ✅ | ✅ | |
| Grafana | observability | ✅ | ✅ | |
| Prometheus | observability | ✅ | ✅ | |
| Home Automation | home-automation | | ✅ | |
| ESPHome | home-automation | | ✅ | |
| RethinkDB | database | | ✅ | |
| Forgejo | self-hosted | ✅ | | |
| Actions-Runner | actions-runner-system | ✅ | ✅ | ✅ |
| Storage (OPC) | storage | ✅ | ✅ | ✅ |
| Kube-Tools | kube-tools | ✅ | ✅ | ✅ |

**Suffix-based domain mapping:**

| Cluster | Suffix | Example (Grafana) |
|---|---|---|
| main | (empty) | `grafana.davidstewen.com` |
| utility | `-utility` | `grafana-utility.davidstewen.com` |
| test | `-test` | `grafana-test.davidstewen.com` |

---

## Node Inventory

### Utility Cluster (blade1-3)
| Host | IP | Role | MAC Address | Disk Serial |
|---|---|---|---|---|
| blade1 | 10.200.15.31 | control-plane | e4:5f:01:50:27:2d | 22061X806385 |
| blade2 | 10.200.15.32 | control-plane | e4:5f:01:ec:16:54 | 220628800784 |
| blade3 | 10.200.15.33 | control-plane | e4:5f:01:ec:16:a2 | 22061X805700 |

Cluster endpoint: `https://10.200.15.251:6443`

### Test Cluster (blade4)
| Host | IP | Role | MAC Address | Disk Serial |
|---|---|---|---|---|
| blade4 | 10.200.15.34 | control-plane | e4:5f:01:ec:16:66 | 22061X806791 |

Cluster endpoint: `https://10.200.15.252:6443`

### Main Cluster (ms1-3, blade5-8, nuc1-2, spark1)
| Host | IP | Role | MAC Address | Disk Serial |
|---|---|---|---|---|
| ms1 | 10.200.15.51 | control-plane | 58:47:ca:77:cf:36 | 1925E20E2038 |
| ms2 | 10.200.15.52 | control-plane | 58:47:ca:78:f1:32 | 220628801124 |
| ms3 | 10.200.15.53 | control-plane | 58:47:ca:78:f8:4a | 22061X806789 |
| blade5 | 10.200.15.35 | worker | e4:5f:01:ec:16:b4 | 220628800811 |
| blade6 | 10.200.15.36 | worker | e4:5f:01:ec:16:a5 | 220628800731 |
| blade7 | 10.200.15.37 | worker | e4:5f:01:ec:16:9c | 220628800801 |
| blade8 | 10.200.15.38 | worker | e4:5f:01:ec:16:5a | 220628800737 |
| nuc1 | 10.200.15.61 | worker | d4:5d:df:1a:27:fe | BTHH811211KF512D |
| nuc2 | 10.200.15.62 | worker | d4:5d:df:1a:28:c4 | BTHH81000E09512D |
| spark1 | 10.200.15.71 | worker | 4c:bb:47:ec:9d:9e | S8C2NE0L208715 |
| spark2 | 10.200.15.72 | worker | 4c:bb:47:ec:9c:99 | S8C2NE0L208538 |

Cluster endpoint: `https://10.200.15.253:6443`

---

## Step 1 — Wipe Utility Nodes (blade1-3)

> **Note:** These `just talos reset-node CLUSTER=main` commands target the **old** talos-mixed main cluster, not the new utility cluster.

These nodes are control-planes in `talos-mixed`'s main cluster. Wipe them and they'll be removed from that cluster.

> **Note:** Use the `talos` justfile module, not the legacy `task` commands.

```bash
# blade1
just talos reset-node CLUSTER=main NODE=blade1

# blade2
just talos reset-node CLUSTER=main NODE=blade2

# blade3
just talos reset-node CLUSTER=main NODE=blade3
```

**Verify each node has rebooted into Talos maintenance mode:**
```bash
talosctl --nodes blade1 get health  # should fail — node is no longer in a cluster
talosctl --nodes blade2 get health  # same
talosctl --nodes blade3 get health  # same
```

You should see a Talos CLI prompt at the serial console. If you see a normal shell, the reset didn't work and you may need to run it again or check IPMI.

---

## Step 2 — Bootstrap Utility Cluster

```bash
just bootstrap talos CLUSTER=utility
just bootstrap apps CLUSTER=utility
```

This runs the full pipeline (justfile modules):

1. **`bootstrap talos`** — generates Talos secrets from 1Password, applies topf config, bootstraps K8s, fetches kubeconfig
2. **`bootstrap apps`** — applies namespaces, secrets, CRDs, then syncs helmfile core apps

> **Why two commands?** The `just` bootstrap module separates Talos infrastructure bootstrap (secrets, topf apply, kubeconfig) from K8s apps bootstrap (namespaces, CRDs, helmfile sync). This separation allows debugging Talos issues separately from K8s app issues.

**Verify the utility cluster:**
```bash
# Nodes
kubectl --context utility get nodes

# Namespaces (should see: external-secrets, flux-system, kube-system, kube-tools, network, observability)
kubectl --context utility get ns

# Flux Kustomizations (all should be Ready)
flux -n flux-system get ks --context utility

# Core apps running
kubectl --context utility get pods -A | grep -E "cilium|coredns|flux|external-secrets|onepassword"

# OP connect status
kubectl --context utility get pods -n external-secrets | grep onepassword

# Helmfile sync
helmfile --kube-context utility --file bootstrap/helmfile/apps.yaml diff
```

**Expected working state before proceeding:**
- ✅ All 3 control-plane nodes are Ready
- ✅ cilium, coredns, cert-manager, external-secrets, onepassword-connect are Running
- ✅ Flux operator and instance are reconciled
- ✅ `flux reconcile` shows all Kustomizations Ready
- ✅ No failed pods

**If something fails:**
- Check `talosctl --nodes blade1 get logs` (or `--nodes blade2`, `--nodes blade3`)
- Check `kubectl --context utility describe pod <pod> -n <namespace>`
- Check `op validate` to ensure 1Password login is active
- Re-run `just bootstrap utility` (it's idempotent; the k8s/bootstrap step has an `AlreadyExists` guard)

---

## Step 3 — Wipe Test Node (blade4)

> **Note:** This `just talos reset-node CLUSTER=main` command targets the **old** talos-mixed main cluster, not the new test cluster.

```bash
just talos reset-node CLUSTER=main NODE=blade4
```

**Verify maintenance mode:**
```bash
talosctl --nodes blade4 get health  # should fail
```

---

## Step 4 — Bootstrap Test Cluster

```bash
just bootstrap talos CLUSTER=test
just bootstrap apps CLUSTER=test
```

Same pipeline as utility but for the single control-plane node.

**Verify the test cluster:**
```bash
kubectl --context test get nodes
flux -n flux-system get ks --context test
kubectl --context test get pods -A | grep -E "cilium|coredns|flux|external-secrets|onepassword"
```

---

## Step 4.5 — Configure DGX Spark Network (Between Steps 4 and 5)

> **CRITICAL:** Before bootstrapping the main cluster, set up **Opnsense static DHCP reservation** for spark1.

spark1 needs a fixed IP address on the LAN so:
- It appears correctly in the main cluster inventory
- Network management tools (Firewall, DNS, monitoring) can locate it
- Talos node discovery doesn't fail due to IP changes

**Actions:**
1. Log into Opnsense firewall (`https://<opnsense-ip>`)
2. Navigate to **Services → DHCP Server → DHCP Static Mappings**
3. Add static reservation:
   - **spark1** — MAC: `4c:bb:47:ec:9d:9e` → IP: `10.200.15.71`
4. Restart DHCP server if needed: `Services → DHCP Server → Restart`
5. Verify reservation appears in **Status → DHCP Leases**

**Why before main cluster bootstrap?**
spark1 is part of the main cluster. If it receives a different IP after being added to the cluster, it can cause:
- CNI (Cilium) pod networking failures
- Inconsistent node addresses in `kubectl get nodes`
- Flux reconciliation issues

spark2 is not in the target topf.yaml configuration and will not be added to the main cluster.

---

## Step 5 — Rebootstrap Main Cluster

Main cluster has 10 nodes (3 control-planes + 5 workers + 2 DGX Spark workers).

> **Note:** spark1 MAC confirmed in `talos/topf/main/topf.yaml`. spark2 is not in the target cluster configuration.

```bash
# Control-planes
just talos reset-node CLUSTER=main NODE=ms1
just talos reset-node CLUSTER=main NODE=ms2
just talos reset-node CLUSTER=main NODE=ms3

# Workers
just talos reset-node CLUSTER=main NODE=blade5
just talos reset-node CLUSTER=main NODE=blade6
just talos reset-node CLUSTER=main NODE=blade7
just talos reset-node CLUSTER=main NODE=blade8
just talos reset-node CLUSTER=main NODE=nuc1
just talos reset-node CLUSTER=main NODE=nuc2

# DGX Spark workers
just talos reset-node CLUSTER=main NODE=spark1
```

**Verify all nodes are in maintenance mode:**
```bash
for node in ms1 ms2 ms3 blade5 blade6 blade7 blade8 nuc1 nuc2 spark1; do
  echo -n "$node: "
  talosctl --nodes $node get health 2>&1 | head -1
done
```

---

## Step 6 — Bootstrap Main Cluster

```bash
just bootstrap talos CLUSTER=main
just bootstrap apps CLUSTER=main
```

**Verify the main cluster:**
```bash
kubectl --context main get nodes
flux -n flux-system get ks --context main
kubectl --context main get pods -A | grep -E "cilium|coredns|flux|external-secrets|onepassword"
```

---

## Step 7 — Post-Bootstrap Validation

### Cluster Health
```bash
# All 3 clusters should show Ready nodes
kubectl --context utility get nodes
kubectl --context test get nodes
kubectl --context main get nodes

# Flux reconciliation across all clusters
for ctx in utility test main; do
  echo "=== $ctx ==="
  flux -n flux-system get ks --context $ctx
  flux -n flux-system get helmrelease -A --context $ctx 2>/dev/null | head -20
done
```

### ExternalSecrets (OP connectivity)
```bash
for ctx in utility test main; do
  echo "=== $ctx ExternalSecrets ==="
  kubectl --context $ctx get externalsecret -A
  kubectl --context $ctx describe clustersecretstore -n external-secrets onepassword-connect-credentials 2>&1 | head -20
done
```

### App Verification
```bash
# Check that critical apps are deployed in main
kubectl --context main get helmrelease -A | grep -E "cert-manager|external-secrets|cilium|cni"

# Check volsync status
kubectl --context main get replicationdestination -A 2>/dev/null || kubectl --context main get replicatedset -A

# Check CNPG backups
kubectl --context main get backup -A 2>/dev/null || kubectl --context main get postgresql -A
```

---

## Step 8 — Push Configs to 1Password

```bash
just template configure  # Render config files (kubeconfig, talosconfig, etc.)
```

> **Note:** The `op.push` Taskfile task (`.taskfiles/onepassword/Taskfile.yaml`) pushes kubeconfig and talosconfig to 1Password fields: `KUBECONFIG_MAIN`, `KUBECONFIG_UTILITY`, `KUBECONFIG_TEST`, `TALOSCONFIG_MAIN`, `TALOSCONFIG_UTILITY`, `TALOSCONFIG_TEST`, plus combined `KUBECONFIG` and `TALCONFIG` flat files.
>
> **Alternative:** `just template init` — initializes configuration files (cluster.toml, age key, deploy key, webhook token).

---

## Step 9 — Cleanup talos-mixed

Once all 3 clusters are verified working:

1. The `clusters/` directory in `talos-mixed` can be archived or removed
2. The old Jinja-based configs are already removed from `talos-home-ops`
3. Consider archiving the `talos-mixed` repository if it's no longer needed

---

## Rollback Plan

If a cluster fails to bootstrap and needs rollback:

1. The Talos nodes can be manually provisioned using the old `talos-mixed` config files if available
2. volsync/CNPG backups can restore app data to a fresh cluster
3. The `just` bootstrap is idempotent — a second `just bootstrap <CLUSTER>` can be run after fixing issues

---

## Multi-Cluster Architecture

### Subdomain Suffix Pattern

All clusters share one domain (`davidstewen.com`) with cluster-specific subdomain suffixes. This avoids the need for separate domain management or cert domains per cluster.

**How it works:**

1. `kubernetes/apps/base/flux-system/cluster-info/configmap.yaml` defines variables:
   - `CLUSTER_NAME` — the cluster name (`main`, `utility`, `test`)
   - `SUBDOMAIN_SUFFIX` — the suffix appended to subdomains
   - `CLUSTER` — used by networking configs as an alias for `CLUSTER_NAME`
   - `DNS_ZONE` — the DNS zone for cert-manager and external-dns

2. Per-cluster `flux-system/cluster-info.yaml` files set the variables:
   - **main:** `SUBDOMAIN_SUFFIX=""`, `CLUSTER_NAME=main`
   - **utility:** `SUBDOMAIN_SUFFIX="-utility"`, `CLUSTER_NAME=utility`
   - **test:** `SUBDOMAIN_SUFFIX="-test"`, `CLUSTER_NAME=test`

3. All cluster-level Kustomizations (network, flux-system, etc.) use `substituteFrom` to reference the cluster-info ConfigMap.

4. Apps reference `${SUBDOMAIN_SUFFIX}` in their postBuild substitutions (via the network Kustomization's `substituteFrom`).

**Example domains:**

| App | Main | Utility | Test |
|---|---|---|---|
| Grafana | `grafana.davidstewen.com` | `grafana-utility.davidstewen.com` | `grafana-test.davidstewen.com` |
| Gatus | `gatus.davidstewen.com` | `gatus-utility.davidstewen.com` | `gatus-test.davidstewen.com` |
| OpenClaw | `openclaw.davidstewen.com` | — | — |
| Home Assistant | — | `hass-utility.davidstewen.com` | — |

### Envoy Gateway (Dual Gateway Model)

Each cluster runs **two Envoy Gateway instances**:

1. **`envoy-external`** — LoadBalancer with static IP, Gatus health-check endpoints, Towonel edge routing
   - `SVC_GATEWAY_EXTERNAL` — per-cluster static LB IP (`192.168.20.32`/`.132`/`.232`)
   - TLS certificate: `${CLUSTER_NAME}-tls` (imported from 1Password or issued by cert-manager)
   - External-dns: `*.external.davidstewen.com`
   - Annotations: `towelon.io/auto-routes: "true"`

2. **`envoy-internal`** — ClusterIP (no external IP), guarded Gatus, no Towonel
   - `SVC_GATEWAY_INTERNAL` — per-cluster static LB IP (`192.168.20.31`/`.131`/`.231`)
   - TLS certificate: `${CLUSTER_NAME}-tls`
   - External-dns: `*.internal.davidstewen.com`
   - Annotations: `gatus.home-operations.com/endpoint: guarded: true`

HTTPRoutes reference both gateways via `parentRefs` with the appropriate `sectionName`.

### Certificate Pipeline

**Import:** `certificates-import` Flux Kustomization imports the wildcard TLS secret from 1Password.

**Issue:** `cert-manager` ClusterIssuer (Let's Encrypt + Cloudflare DNS-01) issues `davidstewen.com` wildcard certificate. Uses `${DNS_ZONE}` variable from cluster-info.

**Export:** `certificates-export` pushes the TLS secret back to 1Password so other clusters can import it.

**Per-cluster sync:** Each cluster has its own `certificates.yaml` referencing the base paths and using cluster-info for substitutions. This ensures each cluster manages its own certificate secret (`${CLUSTER_NAME}-tls`).

### External-DNS (Dual Provider)

Each cluster runs two external-dns instances:

1. **Cloudflare provider** — writes TXT + A records for the envoy-external gateway
   - Owner domain: `k8s.<CLUSTER>.<record_type>.
   - Targets: envoy-external LoadBalancer IP

2. **UniFi webhook provider** — writes TXT + A records for the envoy-internal gateway
   - Owner domain: `k8s.<CLUSTER>.<record_type>.
   - Targets: envoy-internal ClusterIP

Both use TXT records with cluster-specific owners to avoid DNS collisions.

### Component Placement

Components that must run in **every** cluster:
- cilium, coredns (kube-system)
- cert-manager, external-secrets, flux-system
- envoy-gateway, cloudflare-dns, unifi-dns, multus (network)
- kube-tools
- storage (OPC local-hostpath)
- actions-runner-system (ARC controller + runner scale sets)

Components that run only in **main**:
- rook-ceph (distributed storage)
- database (CNPG)
- llm stack (openclaw, litellm, etc.)
- forgejo, gatus, portainer, etc.

Components that run only in **utility**:
- home-automation (esphome, rethinkdb)
- observability (prometheus, grafana)
- tofu-controller (IaC management)

---


---

## 6. CI/CD & GitOps

### 6.1 — Flux Operator with FluxInstance per Cluster

**Current:** In-cluster Flux bootstrap with single ks.yaml in talos-mixed

**Target:** flux-operator with FluxInstance per cluster in talos-home-ops

**Config:**
- Deploy flux-operator in each cluster (base: `kubernetes/apps/base/flux-system/flux-operator.yaml`)
- Create FluxInstance CR per cluster (base: `kubernetes/apps/base/flux-system/flux-instance/` if exists, else via per-cluster overlay)
- Configure per-cluster Git repository sync:
  - Source ref: `main` branch of talos-home-ops
  - Path: `kubernetes/apps/<cluster>/`
  - Interval: 1 minute
- Configure HelmRepository per cluster for app charts
- Configure HelmRelease per cluster overlay

**Test:**
- FluxInstance reconciles successfully in all clusters
- Git sync pulls latest changes from talos-home-ops
- HelmRelease renders and applies correctly
- Flux Kustomization shows Ready status

**Priority:** P0

### 6.2 — GitHub Actions Runners Controller (ARC)

**Current:** Not present in talos-mixed (or using self-hosted runners differently)

**Target:** ARC per cluster with multiple runner scale sets

**Config:**
- Deploy ARC controller in each cluster (base: `kubernetes/apps/base/actions-runner-system/actions-runner-controller/`)
- The base HelmRelease installs `gha-runner-scale-set-controller` from OCI repository
- Deploy runner scale sets per cluster:
  - **`home-ops-runner-${CLUSTER}`** — Runs workflows for the `talos-home-ops` repo
    - `githubConfigUrl: https://github.com/dstewen/talos-home-ops`
    - `maxRunners: ${maxRunners}` (main=6, utility/test=2)
    - Uses `local-hostpath` storage class for runner work volume
    - Uses custom `ghcr.io/dstewen/actions-runner` image with `/home/runner/run.sh` entrypoint
    - Mounts Talos secrets via `talos` secret volume for cluster management
    - `ACTIONS_RUNNER_REQUIRE_JOB_CONTAINER: false` (hosted runners, not container)
  - **`misospace-runner-${CLUSTER}`** — Runs workflows for the `misospace` org
    - `githubConfigUrl: https://github.com/misospace`
    - `runnerScaleSetName: misospace-${CLUSTER}`
    - `securityContext.fsGroup: 123` (required for kubernetes containerMode PVC ownership)
    - Same custom runner image and entrypoint
- Configure ExternalSecret for runner auth:
  - `home-ops-runner-secret` — GitHub PAT from 1Password (1password-${CLUSTER} item)
  - `misospace-runner-secret` — GitHub PAT for misospace org from 1Password
- Configure runner storage:
  - Main: depends on `openebs` (local-hostpath provisioner)
  - Utility/test: depends on `democratic-csi` (labelled `components.storage/driver: democratic-csi`)
  - Runner work volume: 25Gi ReadWriteOnce per runner replica
- Configure runner replica counts:
  - Main: 2 runners per node (maxRunners=6 for 3 nodes)
  - Utility/test: 1 runner per node (maxRunners=2)
  - Misospace utility/test: 2 runners, min=0 (idle when no workflows)

**Test:**
- ARC controller pods are Running in each cluster
- Runner scale sets register with GitHub and appear as available
- Workflows trigger and pick up correct runner pool
- Runner work directory permissions correct (fsGroup: 123 for misospace)
- Talos secrets mount correctly for runner operations

**Priority:** P0

### 6.3 — OpenTofu Controller (tofu-controller)

**Current:** Not present in talos-mixed

**Target:** tofu-controller in utility cluster (centralized IaC management)

**Config:**
- Deploy tofu-controller in utility cluster (base: `kubernetes/apps/base/flux-system/tofu-controller/`)
  - HelmRelease installs `flux-iac/charts/tofu-controller` v0.17.0
  - OCIRepository references the Helm chart from `ghcr.io/flux-iac/charts/tofu-controller`
  - Metrics enabled with ServiceMonitor (Prometheus scraping)
- Configure ExternalSecret for tofu-controller:
  - `terraform-backend-secret` — Garage S3 credentials (access_key/secret_key) from 1Password garage item
  - `terraform-secret` — OP Connect token from 1Password `1password-${CLUSTER}` item
- Deploy Terraform CRDs per infrastructure component (utility cluster):
  - **`authentik`** — Manages Authentik IaC
  - **`garage`** — Manages Garage object storage IaC
  - **`uptimerobot`** — Manages UptimeRobot monitoring IaC
- Configure Terraform backend:
  - S3-compatible storage: Garage (`https://s3.davidstewen.com`)
  - Bucket: `terraform-state`
  - Keys: `authentik/authentik.tfstate`, `garage/garage.tfstate`
  - Path-style access, lockfile enabled
- Configure Terraform source:
  - OCIRepository: `oci://ghcr.io/joryirving/manifests/terraform` (tag: main)
  - Contains terraform configuration files per component
- Configure auto-approve plan:
  - `approvePlan: auto` — plans are auto-approved, no manual intervention needed
  - Run every 12 hours to detect drift

**Test:**
- tofu-controller controller pods Running in utility
- ExternalSecrets reconcile (Garage creds + OP Connect token available)
- Terraform CRDs create and apply successfully
- Terraform state stored in Garage S3
- Auto-approve works (no manual plan approval required)
- Drift detection runs on 12h schedule

**Priority:** P1

### 6.4 — Renovate for Dependency Updates

**Current:** Direct commits to main branch in talos-mixed

**Target:** Renovate automated dependency updates in talos-home-ops

**Config:**
- Deploy Renovate in main cluster (base: `kubernetes/apps/base/renovate/renovate-jobs/template.yaml`)
- Configure Renovate bot with:
  - GitHub app authentication (stored in 1Password)
  - Repository scan: `talos-home-ops`
  - Branch naming: `renovate/<package>` (e.g., `renovate/helm-cilium`)
  - PR automerge: enabled for patch/minor versions
  - PR automerge: disabled for major versions (requires manual review)
  - Schedule: daily check at 06:00 UTC
  - Labels: `dependencies`, `automation`
- Configure package rules:
  - Helm charts: auto-merge patches
  - Container images: auto-merge patches, manual for major
  - GitHub Actions: auto-merge patches
  - Talos/Kubernetes versions: manual only (requires cluster testing first)

**Test:**
- Renovate bot creates PRs for available updates
- PRs have correct labels and branch naming
- Automerge works for patch updates
- Major version updates require manual review

**Priority:** P1

### 6.5 — PR Workflow and Branch Protection

**Current:** Direct commit to main branch in talos-mixed

**Target:** PR workflow in talos-home-ops with AI review

**Config:**
- Configure AI PR review (konflate):
  - Deploy konflate in flux-system
  - Post review comments on PRs automatically
  - Flag security concerns, misconfigurations, and best practice violations
- Configure branch protection (via GitHub UI/repo settings):
  - Require 1 approval for app changes
  - Require 2 approvals for infrastructure changes (topf.yaml, cluster configs)
  - Require CI checks to pass
  - Require PR body to reference related issue
- Configure branch naming convention:
  - `feature/app-name` for app changes
  - `infra/cluster-name` for infrastructure changes
  - `deps/bot-namespace` for dependency updates
  - `docs/something` for documentation changes
- Configure PR template:
  - Checklist for cutover impact (does this affect multiple clusters?)
  - Reference to relevant MIGRATION_PLAN.md section

**Test:**
- PR created for app change → konflate review posted
- PR passes AI review → can be merged
- Merged PR → Flux syncs to target cluster
- Infrastructure change → requires 2 approvals
- Major version update → blocks auto-merge, requires manual review

**Priority:** P1

### 6.6 — tuppr for Automated Upgrades

**Current:** Not present in talos-mixed

**Target:** tuppr in each cluster for automated Kubernetes/Talos upgrades

**Config:**
- Deploy tuppr HelmRelease in each cluster (base: `kubernetes/apps/base/kube-tools/tuppr/` if exists)
- Configure Kubernetes version upgrade policy per cluster:
  - **main:** auto-upgrade when stable, manual approval required
  - **utility:** auto-upgrade when stable
  - **test:** auto-upgrade immediately (for validation)
- Configure Talos version upgrade policy:
  - **main:** test on test cluster first, then utility, then main
  - **utility:** test on test cluster first
  - **test:** auto-upgrade immediately
- Configure upgrade schedule (weekly, weekend)
- Configure upgrade rollback (automatic if health check fails)
- Configure upgrade notifications (Discord, email)

**Test:**
- tuppr detects available upgrade
- Upgrade applied successfully to test cluster
- Upgrade propagated to utility after validation
- Upgrade propagated to main after utility validation
- Rollback triggered on health check failure

**Priority:** P1

## Notes

- **Schematic IDs** are set in `talos/topf/<CLUSTER>/topf.yaml`:
  - CM4 blades: `@schematics/cm4-blade.yaml`
  - NUCs: `@schematics/nuc.yaml`
  - DGX Sparks: `@schematics/dgx.yaml`
- **DGX Spark worker** (spark1) is configured as a worker in the main cluster with confirmed MAC address in `talos/topf/main/topf.yaml`
- **Talos version:** v1.14.5 / Kubernetes v1.37.2
- **Disk encryption:** disabled (`encryptDisk: false`) for all nodes
-- **MTU:** 1500 for all nodes
- **`topf`** generates the machine config from `talos/topf/<CLUSTER>/` and applies via `talosctl`
