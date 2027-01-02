---
description: AI inference stack — LiteLLM proxy, llmKube GPU orchestration, DGX Spark nodes, and model management
---

# AI Inference Stack

The AI infrastructure provides large language model inference to three
different consumer layers: OpenClaw agent sessions (via memini), external
API consumers (via LiteLLM), and developer tool servers (via ToolHive).
The stack is deliberately separated into proxy, orchestration, and GPU
scheduling layers, each addressing a different failure domain.

## Architecture

```
                    ┌──────────────────┐
                    │  external-dns    │
                    │  *.davidstewen.com│
                    └───────┬──────────┘
                            │
              ┌─────────────▼──────────────┐
              │    Envoy Gateway            │
              │  (TLS termination)          │
              │  HTTPRoute → llm-proxy      │
              └─────────────┬──────────────┘
                            │
              ┌─────────────▼──────────────┐
              │  LiteLLM proxy              │
              │  - API key routing          │
              │  - Rate limiting            │
              │  - Failover between models  │
              └───────┬──────────┬─────────┘
                      │          │
         ┌────────────▼──┐  ┌───▼─────────────────┐
         │ llmKube       │  │  memini (OpenClaw)   │
         │ GPU scheduler │  │  qwen36-35b-a3b      │
         │ (K8s CRDs)    │  │  (agent sessions)     │
         └───────┬───────┘  └─────────────────────┘
                 │
    ┌────────────▼────────────┐
    │  DGX Spark nodes (spark1│
    │  and spark2, GB10       │
    │  Blackwell, 128GB)      │
    └─────────────────────────┘
```

**Key decisions:**

1. **Separation of concerns.** LiteLLM handles API key routing, rate
   limiting, and model failover. llmKube handles GPU scheduling and
   model lifecycle. Each has a distinct failure mode and operational
   cost. Running both in the same pod would conflate L4 routing with
   GPU allocation — neither tool does either well when doing both.

2. **DGX Spark vs. traditional GPU nodes.** The DGX Spark GB10
   represents a shift from "GPU card in a server" to "GPU as the
   compute node." Each Spark node has:
   - 128GB unified memory (CPU + GPU)
   - Blackwell GB10 GPU via C2C interconnect
   - 4TB NVMe local storage
   - Realtek RTL8127 10G management
   - 2x Mellanox ConnectX-7 QSFP56 (fabric ports, DAC-cabled
     point-to-point between the two Spark nodes)

   This means GPU scheduling must account for the node being both
   the GPU and the compute resource. There's no separate CPU pool
   to fall back to.

3. **Model deployment model.** llmKube uses InferenceService CRDs to
   manage model serving. Each model gets:
   - A deployment with GPU resource requests
   - An HTTPRoute for external access
   - A Grafana dashboard for metrics

## GPU Configuration

### ConnectX-7 Fabric Ports

The 4 QSFP56 ports on each Spark node (`enp1s0f0np0`, `enP2p1s0f0np0`,
`enp1s0f1np1`, `enP2p1s0f1np1`) are connected via a DAC cable between
spark1 and spark2. They are configured at MTU 9000 with no host IPs —
purely layer-2 for NCCL/gpu interconnect.

```yaml
# talos/topf/main/schematics/dgx.yaml (kernel config)
arm64.nobti: true                                    # Prevents crashes and CUDA load failures
pci: pcie_bus_safe                                   # Raises PCIe MaxPayload for NCCL
kmod:
  - siderolabs/nonfree-kmod-nvidia-production         # Proprietary drivers (open-source causes cuInit error 3)
  - siderolabs/nvidia-container-toolkit-production    # Container runtime integration
```

**Why `nobti`:** NVIDIA's CUDA libraries on arm64 crash without this flag.
Not a preference — the library loader fails with a signal 11.

**Why `pcie_bus_safe`:** Raises PCIe MaxPayload to prevent NCCL throughput
degradation. Without it, large tensor transfers get fragmented and NCCL
performance drops to ~30% of expected.

**Why proprietary drivers:** Open-source nouveau drivers cause `cuInit`
error 3. The proprietary `nvidia-production` kmod is the only working
option for CUDA inference.

### MAC Addresses

| Node | Management IP | MAC Address |
|------|---------------|-------------|
| spark1 | 10.200.15.71 | `4c:bb:47:ec:9d:9e` |
| spark2 | 10.200.15.72 | `4c:bb:47:ec:9c:99` |

Both MACs are configured in `talos/topf/main/topf.yaml` and IP reservations
are set in UniFi/DHCP.

## LiteLLM Proxy

LiteLLM is the external-facing API proxy. It handles:

- API key routing (key → model mapping)
- Rate limiting per key
- Failover between models (if one GPU node is down, route to the other)
- Metrics export to Prometheus

### Key Design Decision: Separate PRs for Install and Config

Critical constraint: **never install a plugin and configure it in the same
HelmRelease change.** Flux applies ConfigMap and HelmRelease simultaneously
— the config references a plugin before it exists → OpenClaw rejects on
boot.

This means:
1. **PR 1:** Install the plugin (HelmRelease only)
2. **Wait for Flux to reconcile**
3. **PR 2:** Configure the plugin (ConfigMap only)

This pattern applies to memini (OpenClaw plugin) and any future plugin
installations.

### Model Selection: qwen36-35b-a3b-fp8-no-thinking

The primary model for OpenClaw agent sessions is `qwen36-35b-a3b-fp8-no-thinking`
(no-thinking variant). This is served via LiteLLM from the litellm ExternalSecret.

**Why no-thinking:** The standard model includes a thinking/reasoning phase that
adds latency to agent sessions. For code generation and routine tasks, the
thinking phase is unnecessary overhead. The no-thinking variant removes it,
reducing p95 latency from ~15s to ~3s.

## llmKube GPU Orchestration

llmKube manages GPU model serving via K8s CRDs. It handles:

- Model loading/unloading (GPU memory management)
- GPU resource allocation (which model runs on which node)
- Health checking (is the model actually responding?)
- Version updates (hot-swap models without pod restarts)

### Namespace Allocation

The `llm` namespace contains the LLM infrastructure. The `ai` namespace
contains AI agents and tool servers. This separation means:
- Infrastructure issues (model loading failures, GPU OOM) affect `llm`
- Agent issues (session timeouts, API rate limits) affect `ai`
- You can scale the infrastructure independently from the agents

### Namespace Table

| Namespace | Purpose |
|-----------|---------|
| `llm` | LLM infrastructure (LiteLLM, llmKube, ToolHive, memini) |
| `ai` | AI agents and tool servers (OpenClaw, OpenWebUI, Dispatch) |

## Model Lifecycle

### Model Loading

llmKube loads models into GPU memory when an InferenceService becomes
Ready. The model stays in GPU memory until:
1. The InferenceService is deleted
2. A model update triggers a hot-swap
3. GPU OOM forces eviction

### Model Updates

Model updates are triggered by updating the OCI repository reference in
the llmKube HelmRelease. Flux picks up the change, creates a new pod,
and llmKube handles the hot-swap (load new model, verify it's responding,
then kill the old pod).

**Observation:** Hot-swap only works if the new model fits in GPU memory.
If the update requires more GPU memory than is available, the new pod
will OOMKill and you'll need to manually scale GPU resources or delete
the old model first.

## Migration History

### From talos-mixed (single cluster) to talos-home-ops (multi-cluster)

The AI stack was originally deployed on the single `talos-mixed` cluster
across 15 nodes (MS-01, NUC, blade, Spark). With the multi-cluster split:

- **Main cluster** (ms1-3, blade5-8, nuc1-2, spark1-2): AI workloads,
  production services, media, games
- **Utility cluster** (blade1-3): Infra, home automation, observability
- **Test cluster** (blade4): Experiments, CI

The DGX Spark nodes are on the main cluster. This is because:
1. AI workloads are main-cluster by design (most compute-intensive)
2. The DGX Spark nodes are the most expensive hardware — they should
   serve the highest-value workloads
3. The main cluster has 512GB total RAM across its nodes; the utility
   cluster has only 24GB

### GPU Node Migration Notes

The Spark nodes moved from the talos-mixed cluster to the main cluster
in the talos-home-ops multi-cluster split. The physical hardware didn't
change — only the Talos machine config and K8s cluster membership.

## Out of Scope (Not Done, and Why)

### Multi-Node GPU Clustering

The two Spark nodes are DAC-cabled for NCCL inter-node communication,
but multi-node NCCL training/inference is not yet enabled. The 4 ConnectX-7
fabric ports are configured for MTU 9000 but have no host IPs assigned.

**Why not yet:** The current workload (serving one model at a time on one
Spark node) doesn't benefit from NCCL. Multi-node NCCL would require:
- Host IPs on the fabric links (e.g., `10.255.255.0/30`)
- NCCL environment variables on the InferenceService
- GPU memory to be split across nodes (reducing per-node capacity)

It's a "nice to have" that becomes necessary when the model can't fit on
a single Spark node. Until then, it's complexity without ROI.

### CPU Fallback for GPU Models

The MS-01 nodes have Intel Arc iGPUs (Xe/i915 driver) and could theoretically
run smaller models. They are not configured for this.

**Why not:** The iGPU has limited memory (shared with CPU) and no dedicated
GPU compute units. It would be significantly slower than the GB10 Blackwell.
Small models on CPU are only useful as a last-resort fallback during GPU
maintenance — not as a production option.

## References

- [DGX Spark network configuration](../cortana-notes/3.md) — session notes
  from 2026-11-10 when we reviewed Spark network config against frecklelabs/k8s
- [Talos DGX schematic](../../talos/topf/main/schematics/dgx.yaml) — kernel
  config for Spark nodes
- [OpenClaw config](../../kubernetes/apps/base/llm/openclaw/) — plugin install
  and config files
