---
description: Naming conventions for hosts, clusters, services, and network zones
---

# Naming Conventions

Names identify provisioned systems and roles. Keep physical component details,
serial numbers, and rack positions in private inventory records.

## Hosts

Use a kind followed by a sequence number:

```text
{kind}{sequence}
```

Examples: `blade01`, `spark01`, `cn01`.

Keep host names independent of the site and rack so moving equipment does not
force a rename. Give a replacement host a new identity and retain the previous
record in private inventory for history.

### Kind prefixes

| Prefix | Use case | Example |
|--------|----------|---------|
| `blade` | Raspberry Pi CM4 compute blades | `blade01`, `blade02` |
| `spark` | NVIDIA DGX Spark GPU nodes | `spark01`, `spark02` |
| `ms` | Main server (MS-01) | `ms01`, `ms02` |
| `cn` | Custom compute nodes | `cn01`, `cn02` |
| `nuc` | Intel NUC nodes | `nuc01`, `nuc02` |

## Clusters

Cluster names follow the pattern `{site}-k8s{sequence}`:

- `main` — main cluster (production workloads)
- `utility` — utility cluster (low-power services)
- `test` — test cluster (experimentation)

Refer to Kubernetes resources by cluster name, not by environment role (production/test).

## Services

Give clients stable DNS aliases for service roles. An alias can move to a new
host without changing client configuration.

### DNS infrastructure

- **External DNS**: Cloudflare managed via `external-dns`
- **Internal DNS**: Pi-hole at `192.168.10.195` (physical Raspberry Pi)
- **In-cluster**: `<service>.<namespace>.svc.cluster.local`
- A second in-cluster Pi-hole instance is planned but not yet configured

### Domain zones

All services use the `davidstewen.com` domain. The zone structure separates
human-facing applications from machine endpoints.

| Zone | Purpose | Example |
|------|---------|---------||
| `*.davidstewen.com` | All services | `grafana.davidstewen.com` |
| `*.api.davidstewen.com` | Kubernetes API endpoints | `api.main.davidstewen.com` |

### Naming pattern

```
<service>.<zone>
```

Examples:

- `grafana.davidstewen.com` — Grafana UI
- `api.main.davidstewen.com` — Kubernetes API endpoint

Hosts and services are different things: a NAS is a physical host; the
share people mount is a service alias. Replace the NAS and only
the alias moves.

## Kubernetes resources

### Clusters

Talos kubeconfig contexts follow the pattern `topf@<cluster>`:

- `topf@main` — main cluster
- `topf@utility` — utility cluster
- `topf@test` — test cluster

### Namespaces

Namespaces are grouped by function:

| Namespace | Purpose |
|-----------|---------|
| `kube-system` | System components (CNI, DNS, cert-manager) |
| `network` | Networking infrastructure (Envoy Gateway, external-dns) |
| `observability` | Monitoring stack (Prometheus, Grafana, Loki) |
| `llm` | LLM infrastructure (LiteLLM, ToolHive, Dispatch, Courier) |
| `database` | Database services (CloudNativePG) |
| `storage` | Storage infrastructure (Rook/Ceph, VolSync) |
| `ai` | AI agents and tool servers |
| `self-hosted` | Self-hosted applications |
| `media` | Media stack (Jellyfin, *arr suite) |
| `home-automation` | Home automation (Home Assistant, Frigate) |
| `downloads` | Download managers (qBittorrent, Bazarr) |

## Management interfaces

A separate management interface uses `{host}-mgmt`. Its existence, access path,
and recovery procedure belong in private operations documentation.


