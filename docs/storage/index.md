---
description: Storage architecture — Ceph, local storage, backups, and image mirroring
---

# Storage

Storage architecture across the home clusters.

## Distributed Storage (Rook/Ceph)

[Rook/Ceph](https://rook.io/) provides distributed block, filesystem, and object storage on **main** cluster.

### Block Storage

- **CephBlockPool**: `ceph-blockpool` (replicated size 3, failure domain: host)
- **StorageClass**: `ceph-block` (default class)
  - RBD image format 2 with features: `layering, fast-diff, object-map, deep-flatten, exclusive-lock`
  - Zstd aggressive compression
  - Trim/discard enabled: `mountOptions: ["discard"]`
  - Volume expansion: allowed, immediate binding
  - Filesystem: ext4

### Filesystem Storage

- **CephFileSystem**: `ceph-filesystem`
  - Metadata pool: replicated size 3
  - Data pool: `data0` (replicated size 3, failure domain: host)
  - MDS: active-standby, 1 active, `system-cluster-critical` priority
  - **StorageClass**: `ceph-filesystem` (not default)

### Object Storage

- **CephObjectStore**: `ceph-objectstore`
  - Metadata pool: replicated size 3 (host failure domain)
  - Data pool: erasure-coded (2 data + 1 coding chunk)
  - Gateway: 2 instances, port 80, `system-cluster-critical` priority
  - **StorageClass**: `ceph-bucket` (region: `ca-west-1`)
  - Route: `rgw.davidstewen.com` via `envoy-internal`

### Ceph Configuration

- **Network**: provider `host`, public `10.69.1.0/24`, cluster `169.254.255.0/24`
- **MSGR2**: required (v2 protocol)
- **Storage**: all nodes, device path filter: `/dev/disk/by-id/nvme-SAMSUNG_MZQL21T9HCJR-.*`
- **CRUSH**: wipe devices from other clusters on cleanup
- **Mgr modules**: diskprediction_local, insights, pg_autoscaler (rook module disabled)
- **Security**: AES-256-CBC only (`aes256k` ciphers), key generation 2, auto rotation
- **CSI read affinity**: disabled (workaround for [ceph-csi#5772](https://github.com/ceph/ceph-csi/issues/5772))

### Ceph CSI Drivers

Deployed via `kubernetes/apps/base/rook-ceph/ceph-csi-drivers/` HelmRelease.

### Monitoring

- Prometheus rules enabled with override for `CephNodeInconsistentMTU` (disabled)
- Dashboard at `rook.davidstewen.com` via `envoy-internal`
- Toolbox enabled for debugging

## Local Storage

### OpenEBS (main cluster)

- **Provisioner**: local-hostpath class
- **Base path**: `/var/mnt/local-hostpath`
- **Class**: `local-hostpath` (not default)
- **Features**: CSI volume snapshots enabled
- **Analytics/loki/minio**: disabled

### democratic-csi (utility, test)

- **Driver**: `local-hostpath`
- **Strategy**: node deployment
- **External provisioner**: enabled with node deployment, strict topology, capacity tracking
- **External snapshotter**: enabled
- **External attacher/resizer**: disabled (not needed for local storage)
- **CSI driver**: `local-hostpath.cluster.local`, storage capacity enabled, File system group policy

### Node Volume Configuration

Each node has local storage configured in Talos via `VolumeConfig` and `UserVolumeConfig`:

| Node | Ephemeral | Local-hostpath | Disk | Size |
|------|-----------|----------------|------|------|
| ms1-3 | system_disk | — | system_disk | 200GB |
| nuc1-2 | system_disk | local-hostpath-400gb | Samsung 860 | 400GB |
| spark1-2 | NVMe | local-hostpath-3tb | SAMSUNG MZALC4T0HBL1-00B07 | 3TB |
| blade5-8 | system_disk | local-hostpath-100gb | WD Blue SN570 | 100GB |

### Filesystem Maintenance

XFS volumes on all nodes have weekly (168h) online maintenance:
- **Trim**: discards unused blocks (SSDs, thin provisioning)
- **Scrub**: checks filesystem metadata integrity

## Backups (Kopia + Kopiur)

### Kopia

[Kopia](https://kopia.io/) provides snapshot-based backup to NFS.

- **Repository**: NFS share on `voyager.internal:/mnt/daena/kubernetes/volsync`
- **Web UI**: `kopia.davidstewen.com` via `envoy-internal`
- **Image**: `ghcr.io/home-operations/kopia:0.23.1`
- **Resources**: 50m CPU / 2Gi memory request, 4Gi limit
- **Security**: read-only root filesystem, all capabilities dropped, no privilege escalation

### Kopiur

[Kopiur](https://kopiur.home-operations.com/) is the VolSync operator for Kopia.

- **Scope**: cluster-wide, all namespaces allowed
- **Mode**: ReadWrite
- **Credential projection**: enabled
- **Encryption**: password from `kopiur-volsync-repository` secret
- **Identity**: hostname = cluster name, username = `namespace-policyName`
- **Catalog**: periodic refresh every 1h, retain 50 per identity
- **Maintenance**:
  - Quick backups: every hour (±10m jitter)
  - Full backup: daily at 3am (±1h jitter, timezone: America/Edmonton)
  - Takeover policy: Force

### VolSync

Volsync uses Kopia as the backend for PVC replication:
- **Source**: ReplicationSource CRDs in application namespaces
- **Destination**: NFS repository on Voyager NAS
- **Protocol**: rsync-tls for cross-cluster sync

## Image Mirroring

### Spegel

[Spegel](https://github.com/awslabs/spegel) provides a local OCI image mirror.

- **Mode**: GrafanaOperator dashboards enabled
- **Service**: host port 29999 for containerd registry
- **Target**: containerd socket at `/run/containerd/containerd.sock`
- **Registry config**: `/etc/cri/conf.d/hosts`
- **Scope**: main cluster only

## NAS / External Storage

### Voyager NAS

Unraid server `voyager.internal` serves:
- NFS share: `/mnt/daena/kubernetes/volsync` (Kopia backup repository)
- NFS/SMB shares for other services
- External-dns publishes internal DNS records for Voyager

### Garage (S3-compatible)

[Garage](https://garagehq.deuxfleurs.fr/) provides S3-compatible object storage (R2 clone).

- **Version**: `v2.6.0` (dxflrs/garage)
- **Node affinity**: worker nodes, preferred arm64
- **Resources**: 100m CPU request, 512Mi limit
- **Web UI**: `garage-webui` (khairul169/garage-webui:1.1.0)
  - API base: `http://garage.storage.svc.cluster.local:3903`
  - S3 endpoint: `http://garage.storage.svc.cluster.local:3900`
  - Admin key from 1Password secret

### Terraform/OpenTofu

Garage infrastructure (buckets, keys) is managed in `terraform/garage/` via `tofu-controller` on the utility cluster. OCI artifact published when `terraform/` changes.

## Storage Classes Summary

| StorageClass | Type | Provisioner | Default | Cluster |
|-------------|------|-------------|---------|---------|
| `ceph-block` | RBD block | Rook-Ceph CSI | Yes | main |
| `ceph-filesystem` | CephFS | Rook-Ceph CSI | No | main |
| `ceph-bucket` | S3 bucket | Rook-Ceph RGW | No | main |
| `csi-ceph-blockpool` | RBD snapshot | Rook-Ceph CSI | No | main |
| `csi-ceph-filesystem` | CephFS snapshot | Rook-Ceph CSI | No | main |
| `local-hostpath` | Local hostpath | OpenEBS/democratic-csi | No | all |

## Private Data

See [Device Inventory](../reference/inventory.md) for the public-facing policy on storage hardware.
