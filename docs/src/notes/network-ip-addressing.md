# Network IP Addressing

## Document Control

| Field | Value |
|-------|-------|
| **Version** | 1.0.1 |
| **Date** | 2026-12-17 |
| **Author** | cortanamira-bot |
| **Scope** | talos-home-ops repository |
| **Source** | `grep -rn '([0-9]{1,3}\.){3}[0-9]{1,3}'` across all YAML, template, and markdown files |

> **Version 1.0.1 Cleanup typos.** Initial MAC Address additions. Cleanup of typos and some device details

> **Version 1.0 Initial release.** IP addresses extracted from configuration files, templates, and migration
documentation. Excludes SNMP OIDs, version numbers, internal localhost addresses (127.0.0.1), and reserved ad
dresses (0.0.0.0, 255.255.255.255).

---

## 1. Management/Node Network — `10.200.15.0/24` (HomeLabServersVLAN VLAN15)

This is the primary management network where all Talos nodes, network equipment, and infrastructure devices r
eside.

| IP Address | Purpose | MAC Address | Source |
|------------|---------|-------------|--------|
| `10.200.15.1` | Default gateway / router |  | `talos/topf/{main,utility,test}/all/20-network-links.yaml.tpl` |
| `10.200.15.31` | **blade1** — utility control-plane node | e4:5f:01:50:27:2d | `talos/topf/utility/topf.yaml` |
| `10.200.15.32` | **blade2** — utility control-plane node | e4:5f:01:ec:16:54 | `talos/topf/utility/topf.yaml` |
| `10.200.15.33` | **blade3** — utility control-plane node | e4:5f:01:ec:16:a2 | `talos/topf/utility/topf.yaml` |
| `10.200.15.34` | **blade4** — test control-plane node | e4:5f:01:ec:16:66 | `talos/topf/test/topf.yaml` |
| `10.200.15.35` | **blade5** — main worker node | e4:5f:01:ec:16:b4 | `talos/topf/main/topf.yaml` |
| `10.200.15.36` | **blade6** — main worker node | e4:5f:01:ec:16:a5 | `talos/topf/main/topf.yaml` |
| `10.200.15.37` | **blade7** — main worker node | e4:5f:01:ec:16:9c | `talos/topf/main/topf.yaml` |
| `10.200.15.38` | **blade8** — main worker node | e4:5f:01:ec:16:5a | `talos/topf/main/topf.yaml` |
| `10.200.15.51` | **ms1** — main control-plane node | 58:47:ca:77:cf:36 | `talos/topf/main/topf.yaml` |
| `10.200.15.52` | **ms2** — main control-plane node | 58:47:ca:78:f1:32 | `talos/topf/main/topf.yaml` |
| `10.200.15.53` | **ms3** — main control-plane node | 58:47:ca:78:f8:4a | `talos/topf/main/topf.yaml` |
| `10.200.15.61` | **nuc1** — main worker node | d4:5d:df:1a:27:fe | `talos/topf/main/topf.yaml` |
| `10.200.15.62` | **nuc2** — main worker node | d4:5d:df:1a:28:c4 | `talos/topf/main/topf.yaml` |
| `10.200.15.71` | **spark1** — main DGX Spark worker | 4c:bb:47:ec:9d:9e | `talos/topf/main/topf.yaml` |
| `10.200.15.72` | **spark2** — main DGX Spark worker | 4c:bb:47:ec:9c:99 | `talos/topf/main/topf.yaml` |
| `10.200.15.228` | Frigate NVR server | `kubernetes/apps/base/home-automation/frigate/` |
| `10.200.15.229` | Syslog collector / target | `talos/topf/{main,utility,test}/all/72-syslog.yaml.tpl` |
| `10.200.15.238` | Frigate camera(s) / device | `kubernetes/apps/base/home-automation/frigate/` |
| `10.200.15.243` | Paperless-ngx scanning device / scanner | `kubernetes/apps/base/self-hosted/paperless-scan/helmrelease.yaml` |

**NOTE:** The subnet range `10.200.15.0` is configured as the node-level network in `30-kubelet.yaml` for each cluster. This appears to be the /24 mask, not a single host.

---

## 2. Cluster VIPs (Talos API Endpoints)

Each cluster has a unique VIP that serves as the Kubernetes API endpoint. These are configured via Layer2VIP
in `20-network-links.yaml.tpl`.

| IP Address | Purpose | Cluster | Source |
|------------|---------|---------|--------|
| `10.200.15.251` | API server VIP | **utility** | `talos/topf/utility/` |
| `10.200.15.252` | API server VIP | **test** | `talos/topf/test/` |
| `10.200.15.254` | API server VIP | **main** | `talos/topf/main/` |

**WARNING:** In commit `a13c640215`, the utility cluster's `certSANs` and `certExtraSANs` were changed from `
10.200.15.253` to `10.200.15.251`. The old value (`10.200.15.253`) was the main cluster VIP, not the utility
VIP. The `MIGRATION_PLAN.md` documents `10.200.15.253` as the main cluster VIP, but the actual `talos/` confi
g files use `10.200.15.254` for main. nmap scan confirmed: utility VIP is `10.200.15.251`, main VIP is `10.20
0.15.254`. The old value `253` does not exist on the network.

---

## 3. Spark/DGX Internal Networks — `10.20.x.x`

The DGX Spark nodes have dual internal network interfaces for GPU Direct/RDMA communication (ConnectX network
 interfaces).

| IP Address | Purpose | Node | Source |
|------------|---------|------|--------|
| `10.20.0.11` | Spark1 ConnectX interface (layer 0) | spark1 | `talos/topf/main/node/spark1/67-connectx-netw
orkInterfaces.yaml` |
| `10.20.1.11` | Spark1 ConnectX interface (layer 1) | spark1 | `talos/topf/main/node/spark1/67-connectx-netw
orkInterfaces.yaml` |
| `10.20.0.12` | Spark2 ConnectX interface (layer 0) | spark2 | `talos/topf/main/node/spark2/67-connectx-netw
orkInterfaces.yaml` |
| `10.20.1.12` | Spark2 ConnectX interface (layer 1) | spark2 | `talos/topf/main/node/spark2/67-connectx-netw
orkInterfaces.yaml` |

---

## 4. Kubernetes Cluster Networks

These are the pod and service CIDRs used by Cilium.

| IP Address | Purpose | Scope | Source |
|------------|---------|-------|--------|
| `10.42.0.0/16` | Pod CIDR (Cilium) | All clusters | `talos/topf/{main,utility,test}/all/10-cluster.yaml` + `cilium/helmrelease.yaml` |
| `10.43.0.0/16` | Service CIDR | All clusters | `talos/topf/{main,utility,test}/all/10-cluster.yaml` |
| `10.43.0.10` | CoreDNS cluster IP | All clusters | `kubernetes/apps/base/kube-system/coredns/helmrelease.yaml` |

---

## 5. Data VLAN Network — `192.168.10.x`

This network is where my gaming workstation resides.

| IP Address | Purpose | Source |
|------------|---------|--------|
| `192.168.10.15` | SynologyNAS | `kubernetes/apps/base/downloads/bazarr/`, `kubernetes/apps/base/storage/garage/` |
| `192.168.10.81` | Paperless scan host | `kubernetes/apps/base/self-hosted/paperless-scan/helmrelease.yaml` |
| `192.168.10.86` | Frigate camera(s) | `kubernetes/apps/base/home-automation/frigate/` |
| `192.168.10.87` | Gaming rig | |
| `192.168.10.122` | Matter Server / HomeKit bridge | `kubernetes/apps/base/home-automation/matter-server/` |
| `192.168.10.124` | Scanservjs scanner | `kubernetes/apps/base/self-hosted/scanservjs/` |
| `192.168.10.195` | DNS forwarder / resolver | `talos/topf/{main,utility,test}/all/21-network.yaml` |
| `192.168.10.23` | Syslog forwarder target | `talos/topf/{main,utility,test}/node/*/32-extensionservices.yam
l` |

---

## 6. Test Network — `192.168.20.x`

This network is used by the Envoy Gateway LoadBalancer services on the **test** cluster.

| IP Address | Purpose | Source |
|------------|---------|--------|
| `192.168.20.0/24` | Envoy Gateway IP range | `kubernetes/apps/test/kube-system/cilium/networking.yaml` |
| `192.168.20.231` | Envoy Gateway **internal** LoadBalancer | `kubernetes/apps/test/network/envoy-gateway.ya
ml` |
| `192.168.20.232` | Envoy Gateway **external** LoadBalancer | `kubernetes/apps/test/network/envoy-gateway.ya
ml` |
| `192.168.20.31` | NFS server / storage target | `MIGRATION_PLAN.md` |
| `192.168.20.32` | NFS server / storage target | `MIGRATION_PLAN.md` |
| `192.168.20.35` | Plex device(s) | `kubernetes/apps/base/media/plex/app/helmrelease.yaml` |
| `192.168.20.38` | qBittorrent download server | `kubernetes/apps/base/downloads/qbittorrent/helmrelease.yam
l` |
| `192.168.20.46` | Forgejo Git server | `kubernetes/apps/base/self-hosted/forgejo/helmrelease.yaml` |
| `192.168.20.134` | Mosquitto MQTT broker | `kubernetes/apps/base/home-automation/mosquitto/helmrelease.yaml
` |

---

## 7. Localhost & Reserved Addresses

These appear frequently but are not routable IPs.

| IP Address | Purpose | Notes |
|------------|---------|-------|
| `127.0.0.1` | Loopback / localhost | Used in `certSANs`, `etcd-defrag`, `garage` config |
| `0.0.0.0` | Bind-all / any interface | Used in `allowedHosts` (Caddy), `allowedCIDRs` (CoreDNS), `networkPo
licy` rules |
| `255.255.255.255` | Broadcast address | PiHole / network configuration |

---

## 8. Public Cloud Addresses

| IP Address | Purpose | Source |
|------------|---------|--------|
| `148.113.195.107` | Columbina server / cloud host | `ansible/columbina/` |

---

## 9. Let's Encrypt / Cloudflare Infrastructure

| IP Address | Purpose | Notes |
|------------|---------|-------|
| `162.159.200.1` | Cloudflare HTTP proxy (edge) | Configured as NTP in `22-time.yaml` — **should verify this
 is correct** |
| `162.159.200.123` | Cloudflare HTTP proxy (edge) | Same as above |
| `1.1.1.1` | Cloudflare DNS | Configured as DNS forwarder in `21-network.yaml` |

---

## 10. Network Scan Results (2026-12-16)

Scanned from `netshoot` pod in `network` namespace on utility cluster.

### `192.168.20.0/24` — 4 hosts up

| IP Address | Hostname / Purpose | Confirmed |
|------------|-------------------|-----------|
| `192.168.20.1` | Router / gateway | Known |
| `192.168.20.3` | fs.com S3400-48T6SP POE switch | Known |
| `192.168.20.132` | **Unknown** — not in config | New |
| `192.168.20.133` | `utility-internal.davidstewen.com` — Envoy Gateway | Confirmed |

### `192.168.10.0/24` — 18 hosts up

| IP Address | Hostname / Purpose | Confirmed |
|------------|-------------------|-----------|
| `192.168.10.1` | Router / gateway | Known |
| `192.168.10.3` | fs.com S3400-48T6SP POE switch | Known |
| `192.168.10.15` | DNS forwarder / PiHole | Confirmed |
| `192.168.10.20` | TPLink T1500G-10MPS POE switch | Known |
| `192.168.10.21` | **Unknown** — not in config | New |
| `192.168.10.22` | **Unknown** — not in config | New |
| `192.168.10.23` | Syslog forwarder target | Confirmed |
| `192.168.10.81` | Paperless scan host | Confirmed |
| `192.168.10.83` | **Unknown** — not in config | New |
| `192.168.10.84` | **Unknown** — not in config | New |
| `192.168.10.85` | **Unknown** — not in config | New |
| `192.168.10.88` | **Unknown** — not in config | New |
| `192.168.10.92` | **Unknown** — not in config | New |
| `192.168.10.93` | **Unknown** — not in config | New |
| `192.168.10.107` | **Unknown** — not in config | New |
| `192.168.10.110` | **Unknown** — not in config | New |
| `192.168.10.146` | **Unknown** — not in config | New |
| `192.168.10.195` | `pi.hole` | Confirmed |
| `192.168.10.198` | **Unknown** — not in config | New |

### `10.200.15.0/24` — 21 hosts up

| IP Address | Hostname / Purpose | Confirmed |
|------------|-------------------|-----------|
| `10.200.15.1` | Gateway | Confirmed |
| `10.200.15.3` | fs.com S3400-48T6SP POE switch | Known |
| `10.200.15.27` | `internal.davidstewen.com` — Envoy Gateway | New |
| `10.200.15.28` | `external.davidstewen.com` — Envoy Gateway | New |
| `10.200.15.31` | **blade1** — utility CP | Confirmed |
| `10.200.15.32` | **blade2** — utility CP | Confirmed |
| `10.200.15.33` | **blade3** — utility CP | Confirmed |
| `10.200.15.34` | **blade4** — test CP | Confirmed |
| `10.200.15.35` | **blade5** — main worker | Confirmed |
| `10.200.15.36` | **blade6** — main worker | Confirmed |
| `10.200.15.37` | **blade7** — main worker | Confirmed |
| `10.200.15.38` | **blade8** — main worker | Confirmed |
| `10.200.15.51` | **ms1** — main CP | Confirmed |
| `10.200.15.52` | **ms2** — main CP | Confirmed |
| `10.200.15.53` | **ms3** — main CP | Confirmed |
| `10.200.15.61` | **nuc1** — main worker | Confirmed |
| `10.200.15.62` | **nuc2** — main worker | Confirmed |
| `10.200.15.71` | **spark1** — main worker | Confirmed |
| `10.200.15.72` | **spark2** — main worker | Confirmed |
| `10.200.15.251` | **Utility VIP** (API server) | Confirmed |
| `10.200.15.254` | **Main VIP - talos-mixed ** (API server) | Confirmed |

> **Note:** `10.200.15.252` (test VIP) and `10.200.15.253` are **not** responding. Confirms: test VIP is `252
` but test cluster (blade4) may not be online/active. No `253` exists — it was the old incorrect utility VIP
from commit `a13c640215` before the fix.
## Summary by Network

| Network | Subnet | Usage | Node Count |
|---------|--------|-------|------------|
| Management | `10.200.15.0/24` | All Talos nodes, infrastructure | 16 nodes |
| DGX RDMA | `10.20.0.0/16`, `10.20.1.0/16` | Spark GPU Direct | 2 nodes |
| Pod CIDR | `10.42.0.0/16` | Kubernetes pods | N/A |
| Service CIDR | `10.43.0.0/16` | Kubernetes services | N/A |
| External | `192.168.10.0/24` | DNS, syslog, upstream services | N/A |
| Test | `192.168.20.0/24` | Envoy Gateway LB IPs | N/A |

---

## Known Issues / TODO

1. **Main VIP mismatch**: `MIGRATION_PLAN.md` documents main VIP as `10.200.15.253`, but `talos/topf/main/all
/20-network-links.yaml.tpl` uses `10.200.15.254`. One of these is wrong.
2. **Utility certSANs**: Commit `a13c640215` fixed the utility VIP from `10.200.15.253` → `10.200.15.251`. Co
nfirm this matches the Layer2VIP config.
3. **Cloudflare NTP**: `162.159.200.1` is Cloudflare's HTTP edge IP, not an NTP server. Consider replacing wi
th `time.cloudflare.com` or a proper NTP source.
4. **Unifi DNS** (`10.200.15.243`): Appears as a secondary DNS target. Verify this is still active.
node@openclaw-test-575fdb9475-zp4wp:~/.openclaw/workspace-coder/talos-home-ops/docs/src/notes$
