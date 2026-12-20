---
description: Node specifications and configuration — hardware inventory, Talos schematics, and GPU setup
---

# Compute

Hardware inventory and Talos configuration for all cluster nodes.

## Main Cluster Nodes

The main cluster has 10 nodes across 4 hardware types:

### MS-01 (Intel Xeon D) — Control Plane

| Node | IP | Role | GPU | Disk | Schematic |
|------|-----|------|-----|------|-----------|
| ms1 | 10.200.15.51 | control-plane | Intel Arc (Xe) | — | `minforums-ms1.yaml` |
| ms2 | 10.200.15.52 | control-plane | Intel Arc (Xe) | — | `minforums-ms1.yaml` |
| ms3 | 10.200.15.53 | control-plane | Intel Arc (Xe) | — | `minforums-ms1.yaml` |

- Intel Xeon D processors with Intel Arc integrated GPUs
- Kernel: `i915.enable_guc=3` for Intel GPU, `xe.force_probe=a7a0` for Xe driver
- Extensions: gasket-driver, i915, intel-ucode, mei, thunderbolt, xe
- NFD labels: `node.kubernetes.io/gpu: "true"` for GPU workloads

### Bosgame M5 (i9-13900H)

| Node | IP | Role | GPU | Disk | Schematic |
|------|-----|------|-----|------|-----------|
| nuc1 | 10.200.15.61 | worker | Intel UHD | Samsung 860 400GB | `nuc.yaml` |
| nuc2 | 10.200.15.62 | worker | Intel UHD | Samsung 860 400GB | `nuc.yaml` |

- Intel Core i9-13900H, NUC form factor
- Kernel: `console=ttyS0,115200`
- Extensions: nut-client, util-linux-tools
- UDEV rules: Intel GPU device nodes (`card*`, `renderD*`) mapped to group 44
- OSDCAM USB serial symlink via udev rule

### DGX Spark (NVIDIA GB10) — GPU Nodes

| Node | IP | Role | GPU | Fabric | Schematic |
|------|-----|------|-----|--------|-----------|
| spark1 | 10.200.15.71 | worker | Blackwell GB10 | ConnectX-7 | `dgx.yaml` |
| spark2 | 10.200.15.72 | worker | Blackwell GB10 | ConnectX-7 | `dgx.yaml` |

- **SoC**: NVIDIA GB10 (Grace ARM64 12-core + Blackwell GPU via C2C)
- **Memory**: 128GB unified memory
- **Storage**: 4TB NVMe (SAMSUNG MZALC4T0HBL1-00B07)
- **Fabric**: 2x Mellanox ConnectX-7 QSFP56 (enp1s0f1np1, enP2p1s0f1np1)
  - MTU 9000 (jumbo frames) for NCCL
  - Direct DAC link between spark1 and spark2
  - RoCE configured: `arp_ignore=1`, `arp_announce=2`
  - GID index 3 confirmed (10.20.0.11 / 10.20.1.11)
- **Kernel**: `arm64.nobti` (required for GB10), `pci=pcie_bus_safe` (raises PCIe MaxPayload to 512B for NCCL throughput)
- **Drivers**: Proprietary NVIDIA `nonfree-kmod-nvidia-production` (open-source causes cuInit error 3)
- **Extensions**: iscsi-tools, lldpd, nvidia-container-toolkit-production
- **Sysctl**: `vm.compaction_proactiveness=0` (disable proactive compaction to avoid GPU stalls on pinned unified memory)

### Raspberry Pi CM4 Blades

| Node | IP | Role | Disk | Schematic |
|------|-----|------|------|-----------|
| blade5 | 10.200.15.35 | worker | WD Blue SN570 500GB | `cm4-blade.yaml` |
| blade6 | 10.200.15.36 | worker | WD Blue SN570 500GB | `cm4-blade.yaml` |
| blade7 | 10.200.15.37 | worker | WD Blue SN570 500GB | `cm4-blade.yaml` |
| blade8 | 10.200.15.38 | worker | WD Blue SN570 500GB | `cm4-blade.yaml` |

- Raspberry Pi Compute Module 4 (CM4), 8GB RAM
- ARM64 kernel with `arm_boost=1`, over_voltage=6, arm_freq=2000
- U-Boot bootloader, BCM2711 device tree
- Extensions: nut-client, util-linux-tools
- Each node has a local-hostpath partition (100GB) on SN570

## Volume Configuration

Talos provisions local storage via `VolumeConfig` and `UserVolumeConfig`:

| Node type | Ephemeral | Local-hostpath | Selector | Size |
|-----------|-----------|----------------|----------|------|
| ms1-3 | system_disk | — | system_disk | 200GB |
| nuc1-2 | system_disk | local-hostpath-400gb | `Samsung SSD 860 && !system_disk` | 400GB |
| spark1-2 | NVMe | local-hostpath-3tb | `SAMSUNG MZALC4T0HBL1-00B07` | 3TB |
| blade5-8 | system_disk | local-hostpath-100gb | `WD Blue SN570 500GB` | 100GB |

## GPU Configuration

### NVIDIA GPU (spark1, spark2)

The NVIDIA GPU operator is configured with DRA (Dynamic Resource Allocation):

- **Operator**: `nvidia-gpu-operator` in `kube-system`
  - `driver.enabled: false` — drivers managed by Talos extensions
  - `toolkit.enabled: false` — container toolkit from Talos extensions
  - `devicePlugin.enabled: false` — replaced by DRA
  - `dra.enabled: true` — dynamic GPU slicing (cores, memory, etc.)
  - `nfd.enabled: false` — uses kube-system NFD instead
  - `dcgmExporter.enabled: true` — DCGM metrics for monitoring
  - `hostPaths.driverInstallDir: /usr/local` — Talos installs drivers here
  - Toleration: all nodes (control-plane + worker)

- **Device Plugin**: `nvidia-device-plugin` — NOT deployed (replaced by DRA)

- **Power Limit**: `nvidia-power-limit` DaemonSet
  - Sets `nvidia-smi -pm 1` (performance mode) and `-pl 300` (300W limit)
  - Runs on GPU nodes with `runtimeClassName: nvidia`

- **Intel GPU**: `intel-gpu-resource-driver`
  - CDI (Container Device Interface) with static/dynamic paths in `/run/cdi`
  - Targets nodes with `topology.kubernetes.io/gpus: amd` label
  - Toleration: `llm-workload` taint

### AMD GPU (k8s-gpu-dra-driver)

- CDI with dynamic path in `/run/cdi`
- Node selector: `topology.kubernetes.io/gpus: amd`
- Toleration: `llm-workload` taint

## Node Feature Discovery

NFD runs on all nodes via `NodeFeatureDiscovery` in `kube-system`:

```yaml
worker:
  config:
    core:
      labelSources: ["all"]
```

Custom rules detect:
- **Intel GPU**: PCI device `8086` class `0300/0380/a7a0` → label `intel.feature.node.kubernetes.io/gpu: "true"`
- **Google Coral**: USB device
- **NESDR RTL-SDR**: USB device
- **Aeotec Z-Wave**: USB device
- **VLAN**: network interface

## Filesystem Maintenance

XFS volumes on all nodes have weekly (168h) online maintenance:
- **Trim**: discards unused blocks (SSDs, thin provisioning)
- **Scrub**: checks filesystem metadata integrity

## Schematic Registry

Node schematics are in `talos/topf/main/schematics/`:

| Schematic | Nodes | Purpose |
|-----------|-------|---------|
| `minforums-ms1.yaml` | ms1-3 | Control plane, Intel Arc GPU, Gasket/Thunderbolt |
| `nuc.yaml` | nuc1-2 | Intel NUC, serial console, NUT |
| `dgx.yaml` | spark1-2 | NVIDIA GB10, proprietary drivers, NCCL fabric |
| `cm4-blade.yaml` | blade5-8 | Raspberry Pi CM4, U-Boot, NUT client |

Schematics are referenced via `schematicId` in `topf.yaml` and resolved during Talos config generation.
