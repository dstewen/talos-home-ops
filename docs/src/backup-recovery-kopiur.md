---
description: Kopiur backup system — PVC snapshot management, repository configuration, and snapshot policies
---

# Backup and Recovery — Kopiur

The backup system uses **Kopiur** (built on Kopia) for PVC-level snapshots
and **CloudNativePG**'s built-in Barman integration for database backups.
These serve different recovery objectives and should not be confused.

## What Kopiur Backs Up

Kopiur backs up persistent volume claims (PVCs). It watches PVC resources
in the cluster, creates Kopia snapshots of their contents, and stores
them in a repository (NFS at `192.168.10.15`, path `/volume2/piNFS01/kopia-backups`).

**What this covers:** Application data — databases (non-CNPG), file storage,
config volumes, user uploads, message queues, etc.

**What this does NOT cover:** CNPG databases. CloudNativePG has its own
backup system using Barman. It uses WAL archiving + base backups to MinIO.
Kopiur does not manage CNPG databases.

## What Kopiur Does NOT Back Up

- **CNPG databases** — These use CloudNativePG's built-in backup mechanism
  (Barman → MinIO), not Kopiur.
- **etcd** — Cluster state is backed up by Talos/Linux mechanisms, not
  Kopiur.
- **Talos machine configs** — These are in git (topf templates). Backing
  up configs in git is more appropriate than backing up in a storage
  system.

## Kopiur Components

### HelmRelease

Kopiur is deployed via HelmRelease in the `storage` namespace. It installs
two components:
- **Controller** — Watches PVCs, creates SnapshotPolicy and SnapshotSchedule
  resources, manages snapshot lifecycle
- **Webhook** — Validates PVC changes, provides application-consistent
  pre/post hooks

Config: `credentialProjection.enabled: true`, `installScope: cluster`.

### ClusterRepository

Kopiur uses a `ClusterRepository` CRD for the repository configuration.

**Current repository** (`kubernetes/apps/base/storage/kopiur/repository/repository.yaml`):
- Name: `volsync`
- Backend: NFS at `192.168.10.15:/volume2/piNFS01/kopia-backups`
- AllowedNamespaces: all (no restrictions)
- Encryption: password from ExternalSecret `kopiur-volsync-repository` (key `KOPIA_PASSWORD`)
- Catalog: periodic refresh every 1h, retain 50 per identity
- Maintenance: quick every hour (+/-10m jitter), full at 03:00 (+/-1h jitter)
- Mode: ReadWrite
- Identity: hostname=`${CLUSTER}`, username=`{namespace}-{policyName}`
- Mover: runs as UID 1000/GID 100, fsGroup 100

### SnapshotPolicy

A `SnapshotPolicy` defines:
- **Which PVCs to back up** (label selector match)
- **Retention rules** (how many snapshots to keep)
- **Application-consistent hooks** (pre-snapshot script, post-snapshot script)
- **Schedule** (cron expression for when to take snapshots)

**CRITICAL — PVC naming:** Kopiur's SnapshotPolicy requires the PVC name
to match the workload name. If a workload creates PVCs with different
names (e.g., a StatefulSet with `volumeClaimTemplates` generates
`<statefulset>-<volume>-0`), the SnapshotPolicy will not find the PVC.

**Solution:** When PVC naming doesn't match the workload name, convert the
workload from a StatefulSet to a Deployment so you can explicitly name the
PVC to match the workload. This is what we did for `mosquitto` in the
`home-automation` namespace.

### SnapshotSchedule

A `SnapshotSchedule` defines the frequency and retention for snapshots.
It references a SnapshotPolicy and applies the retention rules.

## Backup Chain (Kopiur + External Targets)

The current backup chain for Kopiur:

```
PVC → Kopia snapshot → NFS (192.168.10.15)
```

**NFS (current):** Primary backup target. Kopia stores snapshots on the
NFS share at `192.168.10.15:/volume2/piNFS01/kopia-backups`. This is
fast (local network) and persistent.

Other NFS services in the infrastructure also target `192.168.10.15`:
- bazarr, immich, paperless-scan, kopia, garage, frigate, frigate,
  paperless all use this NFS server for shared storage.

## CNPG Backup (Separate from Kopiur)

CloudNativePG databases use a completely different backup system:

```
CNPG → WAL archiving + base backup → Barman → MinIO
```

CNPG manages its own backups through:
- **Continuous archiving:** WAL files are streamed to Barman continuously
- **Base backups:** Full database snapshots taken on a schedule
- **Barman:** Backup management tool that handles retention and restoration

**Key difference from Kopiur:** CNPG backups are application-consistent
by design (Barman coordinates with PostgreSQL to create a consistent
snapshot). Kopiur snapshots are block-level — they capture the PVC at
a point in time, which requires application-level hooks for consistency.

## Configuration Examples

### Repository CRD

```yaml
apiVersion: kopiur.home-operations.com/v1alpha1
kind: ClusterRepository
metadata:
  name: volsync
spec:
  allowedNamespaces:
    all: true
  backend:
    filesystem:
      path: /repository
      volume:
        nfs:
          path: /volume2/piNFS01/kopia-backups
          server: 192.168.10.15
  encryption:
    passwordSecretRef:
      key: KOPIA_PASSWORD
      name: kopiur-volsync-repository
      namespace: storage
  maintenance:
    enabled: true
    schedule:
      quick:
        cron: "0 * * * *"
        jitter: 10m
      full:
        cron: "0 3 * * *"
        jitter: 1h
```

### SnapshotPolicy CRD

```yaml
apiVersion: kopiur.home-operations.com/v1alpha1
kind: SnapshotPolicy
metadata:
  name: mosquitto-policy
  namespace: storage
spec:
  pvcSelector:
    matchLabels:
      kopiur.home-operations.com/backup: mosquitto
  schedule: "0 */6 * * *"  # Every 6 hours
  retention:
    hourly: 24
    daily: 7
    weekly: 4
  hooks:
    pre:
      command: ["/bin/sh", "-c", "mosquitto_sub -t '$SYS/broker/messages/send' -C"]
    post:
      command: ["/bin/sh", "-c", "mosquitto_pub -t 'backups/completed' -m 'ok'"]
```

## Known Issues and Lessons Learned

### StatefulSet PVC Naming Mismatch

**Problem:** Mosquitto was a StatefulSet with `volumeClaimTemplates: config`,
resulting in PVC name `mosquitto-config-0`. Kopiur SnapshotPolicy requires
the PVC name to match the workload name (expecting `mosquitto`).

**Fix:** Switched Mosquitto from StatefulSet to Deployment with an explicit
PVC named `mosquitto`.

**PR:** This was fixed in PR #1163 (branch: `bot/fix-mosquitto-kopiur-storage`).

### MountPath Schema Validation

**Problem:** Direct `mountPath` usage in the HelmRelease failed Flux schema
validation at `/persistence/data/mountPath`.

**Fix:** Replaced direct `mountPath` with `globalMounts[].path` in the
HelmRelease values. This follows the app-template chart's actual schema
structure.

**PR:** This was fixed in PR #1166 (branch: `bot/fix-moskitto-mountpath-schema`).

### Cascade Deletion of Snapshots

**Problem:** When switching from StatefulSet to Deployment, Kopiur's
controller created policies but immediately executed deletion cascade
due to stale snapshot references from the old PVC.

**Fix:** Restarted `kopiur-controller` and `kopiur-webhook` pods to
clear stale state. Verified that the controller correctly discovers the
new PVC and creates fresh policies.

### Webhook TLS Issues

**Problem:** Kopiur webhook had TLS endpoint errors, preventing it from
processing pre/post hooks for application-consistent snapshots.

**Fix:** Restarted `kopiur-webhook` pod. The webhook recovered and
endpoints became healthy. If this happens again, check that the webhook
certificate is valid and not expired.

## Backup Strategy

### Recovery Objectives

| Workload | RPO | RTO | Backup System |
|----------|-----|-----|---------------|
| CNPG databases | Near-zero (WAL) | < 1 hour | CNPG + Barman |
| Mosquitto | 6 hours | < 1 hour | Kopiur (hourly) |
| Application PVCs | 6-24 hours | < 4 hours | Kopiur (daily) |
| Config (git) | 0 (git history) | < 5 minutes | Git |

### Retention Policy

- **Hourly:** 24 snapshots (1 day)
- **Daily:** 7 snapshots (1 week)
- **Weekly:** 4 snapshots (1 month)

This is the current retention policy in the SnapshotPolicy CRD. It can
be adjusted per-workload based on storage availability and recovery
requirements.

## References

- [MIGRATION_PLAN.md](../../MIGRATION_PLAN.md) — multi-cluster migration
  plan with backup considerations
- [kopiur repository config](../../kubernetes/apps/base/storage/kopiur/repository/repository.yaml)
- [kopiur helmrelease](../../kubernetes/apps/base/storage/kopiur/helmrelease.yaml)
