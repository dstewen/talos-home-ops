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

- `fairy-k8s01` — primary site (main cluster)
- `utility-k8s01` — utility cluster
- `test-k8s01` — test cluster

Refer to Kubernetes resources by cluster name, not by environment role (production/test).

## Services

Give clients stable DNS aliases for service roles. An alias can move to a new
host without changing client configuration.

### Domain zones

| Zone | Purpose | Example |
|------|---------|---------|
| `*.freckle.tools` | Human-facing applications | `grafana.fairy.freckle.tools` |
| `*.freckle.services` | Machine endpoints (APIs, webhooks) | `api.fairy-k8s01.freckle.services` |
| `*.freckle.network` | Physical infrastructure (BMCs, switches) | `cn01-mgmt.btx1.freckle.network` |
| `*.freckle.media` | Media stack | `sonarr.fairy.freckle.media` |
| `*.davidstewen.com` | External-facing (legacy/retained) | `davidstewen.com` wildcards |

### Naming pattern

```
<service>.<cluster-or-site>.<zone>
```

Examples:

- `grafana.fairy.freckle.tools` — Grafana UI on the fairy cluster
- `api.fairy-k8s01.freckle.services` — Kubernetes API endpoint
- `cn01-mgmt.btx1.freckle.network` — BMC management interface

Hosts and services are different things: a NAS is a host on `.network`; the
share people mount is a service alias on `.tools`. Replace the NAS and only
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

## Domain label conventions

Two label sets with different meanings:

| Physical site label | Environment label |
|---------------------|-------------------|
| `btx1` — the house (primary site) | `fairy` — the house's environment name |
| `den1` — the colo | `atlantis` — the colo's environment name |

A datacenter is always named by site: moving it is a new site, not a lift. The
environment names stay put through a move, so every `.network` name changes
and nothing on `.tools` or `.services` does.
