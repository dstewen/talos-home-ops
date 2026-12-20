---
description: Primary site (fairy) infrastructure — the house where the main cluster runs
---

# Fairy Site

The **fairy** site is the primary environment for the home Kubernetes infrastructure.
It is the physical house (site label: `btx1`) where the main cluster runs.

## Site Identity

| Attribute | Value |
|-----------|-------|
| **Environment name** | `fairy` |
| **Site label** | `btx1` (the house) |
| **Cluster** | `main` (Talos: `fairy-k8s01`) |
| **Purpose** | Production workloads, hyper-converged storage |

## Infrastructure

### Network

- **Router**: UniFi UDM-SE (DHCP, DNS, routing)
- **DNS**: CoreDNS (cluster-internal) + external-dns (Cloudflare + UniFi)
- **Cable**: Cat6a to main distribution point

### Power

- **UPS**: [NUT](https://network-ups.org/) monitored via siderolabs/nut-client extension
- **PDU**: Standard household circuit

### Cooling

- **Active**: Room HVAC (house climate control)
- **Passive**: Node thermal throttling via node-feature-discovery rules

## Node Layout

The main cluster runs on 10 nodes across 4 hardware types:

### Control Plane (3 nodes)

| Node | Type | IP | GPU |
|------|------|-----|-----|
| ms1 | MS-01 (Intel Xeon D) | 10.200.15.51 | Intel Arc (Xe) |
| ms2 | MS-01 (Intel Xeon D) | 10.200.15.52 | Intel Arc (Xe) |
| ms3 | MS-01 (Intel Xeon D) | 10.200.15.53 | Intel Arc (Xe) |

### Compute (2 nodes)

| Node | Type | IP | GPU | Storage |
|------|------|-----|-----|---------|
| spark1 | NVIDIA DGX Spark (GB10) | 10.200.15.71 | Blackwell GB10 | 4TB NVMe |
| spark2 | NVIDIA DGX Spark (GB10) | 10.200.15.72 | Blackwell GB10 | 4TB NVMe |

### Workloads (5 nodes)

| Node | Type | IP | Storage |
|------|------|-----|---------|
| nuc1 | Intel NUC (i9-13900H) | 10.200.15.61 | Samsung 860 400GB |
| nuc2 | Intel NUC (i9-13900H) | 10.200.15.62 | Samsung 860 400GB |
| blade5 | Raspberry Pi CM4 | 10.200.15.35 | WD Blue SN570 500GB |
| blade6 | Raspberry Pi CM4 | 10.200.15.36 | WD Blue SN570 500GB |
| blade7 | Raspberry Pi CM4 | 10.200.15.37 | WD Blue SN570 500GB |
| blade8 | Raspberry Pi CM4 | 10.200.15.38 | WD Blue SN570 500GB |

## Related Sites

| Site Label | Environment | Purpose |
|------------|-------------|---------|
| `btx1` (fairy) | Primary house | Main cluster, production |
| `den1` (atlantis) | Colocation | Future/secondary site |

The site label (`btx1`) is the physical location. The environment name (`fairy`)
is the Kubernetes naming prefix. Moving the cluster to a new location changes
the site label but not the environment name — all `.network` names change,
nothing on `.tools` or `.services` does.

## Private Data

Physical topology, rack positions, wiring diagrams, and cable management
belong in private inventory records. This doc describes the environment
identity and node inventory only.
