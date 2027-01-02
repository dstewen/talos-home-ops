---
description: AI inference stack — LiteLLM proxy, llmKube GPU orchestration, RTX 3090 pool, DGX Spark nodes, and model management
---

# AI Inference Stack

The AI infrastructure provides large language model inference to four
different consumer layers: OpenClaw agent sessions (via OpenClaw config),
memini (OpenClaw plugin), ToolHive MCP servers, and external API consumers
(via LiteLLM). The stack is separated into proxy, orchestration, and GPU
scheduling layers, each with distinct failure modes.

## Architecture

```
                    ┌──────────────────┐
                    │  external-dns    │
                    │  *.davidstewen.com│
                    └───────┬──────────┘
                            │
              ┌─────────────▼──────────────┐
              │    Envoy Gateway            │
              │  TLS: davidstewen-com-tls  │
              │  HTTPRoute → <namespace>/   │
              └─────────────┬──────────────┘
                            │
              ┌─────────────▼──────────────┐
              │  LiteLLM proxy              │
              │  - API key routing          │
              │  - Rate limiting            │
              │  - Model routing/failover   │
              └───────┬──────────┬─────────┘
                      │          │
         ┌────────────▼──┐  ┌───▼─────────────────┐
         │ llmKube       │  │  OpenClaw config     │
         │ GPU scheduler │  │  primary:            │
         │ (K8s CRDs)    │  │  qwen3.8-flash-next  │
         │               │  │  fallback: qwen3.8-  │
         │               │  │  27b, flash-next     │
         └───────┬───────┘  └─────────────────────┘
                 │
    ┌────────────▼────────────────────────────────┐
    │  GPU hardware                               │
    │  - DGX Spark (spark1/2, GB10 Blackwell)     │
    │  - RTX 3090 (ganyu, egpu pool)              │
    │  - Intel iGPU (ms1-3, nuc1-2, xe driver)    │
    └─────────────────────────────────────────────┘
```

**Key decisions:**

1. **Separation of concerns.** LiteLLM handles API key routing, rate
   limiting, and model failover. llmKube handles GPU scheduling and
   model lifecycle. Running both in the same pod would conflate L4
   routing with GPU allocation.

2. **Model routing through llmKube.** The `nvidia` ModelPool on the RTX
   3090 (ganyu) routes between `qwen3.8-27b` (vLLM, default) and
   `muse-glimmer` (llama.cpp). LiteLLM points every 3090-backed model
   at the router (`nvidia-router-proxy.llm.svc:8080`), never a member's
   own Service. Swaps are demand-driven with `swapPolicy: reclaim` (5m
   idle reclaim, 240s swap budget). A `muse-fallthrough` rule lets
   muse requests hit 27B if idle, but not the reverse.

3. **Multi-device GPU pool.** llmKube supports multiple GPU types:
   - **NVIDIA** (RTX 3090, DGX Spark Blackwell): `gpu: { count: 1 }`
   - **Intel iGPU** (MS-01, NUC): via `components/gpu` ResourceClaimTemplate
   - **AMD Strix** (Habana Gaudi): shared `llama-strix-gpu` template

## GPU Hardware Inventory

### RTX 3090 (ganyu)

The RTX 3090 is an eGPU on a single node, serving as one exclusive slot
for the `nvidia` ModelPool. It's shared by `qwen3.8-27b` (vLLM, default
resident) and `muse-glimmer` (llama.cpp). At most one is `Ready`; the
operator holds the other at `replicas: 0` / `Stopped`.

**Pool configuration** (`kubernetes/apps/base/llm/litellm/nvidia-pool.yaml`):
- `swapPolicy: reclaim` (once 27B idle for 5m, card returns to muse)
- `swapBudget: 240s` (240s to warm up a cold-swap)
- `default: qwen3.8-27b`
- Members: `qwen3.8-27b` (vLLM) and `muse-glimmer` (llama.cpp)
- Fallthrough: `muse-fallthrough` rule lets muse requests hit 27B if idle

**Model cache:** `llmkube-ganyu-cache` — 150Gi local-hostpath PVC for
model weights on the ganyu node.

### DGX Spark (spark1, spark2)

The DGX Spark GB10 represents a shift from "GPU card in a server" to
"GPU as the compute node."

Each Spark node:
- 128GB unified memory (CPU + GPU via C2C interconnect)
- Blackwell GB10 GPU
- 4TB NVMe physical (3TB user volume: `SAMSUNG MZALC4T0HBL1-00B07`)
- 500GB ephemeral NVMe (OS/system)
- Realtek RTL8127 10G management (enP7s7)
- 2x Mellanox ConnectX-7 QSFP56 (fabric: enp1s0f1np1, enP2p1s0f1np1)

**Kernel config** (`talos/topf/main/schematics/dgx.yaml`):
```yaml
extraKernelArgs:
  - arm64.nobti                                    # Prevents crashes, CUDA load failures
  - pci=pcie_bus_safe                              # Raises PCIe MaxPayload for NCCL (~130→~178 Gb/s)
systemExtensions:
  - siderolabs/nonfree-kmod-nvidia-production       # Proprietary (open-source → cuInit error 3)
  - siderolabs/nvidia-container-toolkit-production
sysctl:
  net.ipv4.conf.all.arp_ignore: "1"                 # RoCE: ARP only on receiving interface
  net.ipv4.conf.all.arp_announce: "2"               # RoCE: respond via best interface
  vm.compaction_proactiveness: "0"                  # GB10: disable proactive compaction (GPU stalls on pinned memory)
```

**ConnectX-7 fabric IPs:**
| Node | Interface | IP |
|------|-----------|-----|
| spark1 | enp1s0f1np1 | 10.20.0.11/24 |
| spark1 | enP2p1s0f1np1 | 10.20.1.11/24 |
| spark2 | enp1s0f1np1 | 10.20.0.12/24 |
| spark2 | enP2p1s0f1np1 | 10.20.1.12/24 |

Connected via DAC cable, MTU 9000 for NCCL jumbo frames.

**Model cache:** `llmkube-skirk-cache` — 500Gi local-hostpath PVC on
blade nodes for Strix models (qwen3.8-flash-next via gufo runtime).
The gufo InferenceService sets `skipModelInit: true` and reads models
from the skirk cache by path.

### Intel iGPU (MS-01, NUC)

MS-01 nodes (ms1-3) and NUCs (nuc1-2) have Intel iGPUs with:
- `xe.force_probe=a7a0` (Xe driver, not i915)
- `i915.enable_guc=3` (GuC firmware, fallback)
- Labeled `node.kubernetes.io/gpu: "true"`
- i915 driver + Xe driver available (xe takes precedence)
- gasket driver present (Habana/Gaudi, not currently used on these nodes)

**Model cache:** `llmkube-ganyu-cache` — shared 150Gi PVC used by
Intel iGPU workloads too (the "ganyu" name comes from the RTX 3090,
but the PVC is used across nodes via CephFS).

## Model Inventory

### Primary models (OpenClaw)

**`kubernetes/apps/base/llm/openclaw/configmap.yaml`:**
- Primary: `litellm/qwen3.8-flash-next-chat` (enable_thinking: false)
- Fallback: `litellm/qwen3.8-flash-next`, `litellm/qwen3.8-27b`, `litellm/qwen3.8-27b-chat`
- Aliases: skirk (flash-next), skirk-chat (flash-next-chat), nvidia (27b), nvidia-chat (27b-chat)
- Prompt caching enabled on all (`cache_prompt: true`)

### Memini models

**`kubernetes/apps/base/llm/memini/litellmkey.yaml`:**
- local-pool-chat (muse-glimmer, qwen3.8-flash-next)
- muse-glimmer
- qwen3.8-27b-chat
- qwen3.8-flash-next-chat
- qwen3.8-flash-next
- embed (Qwen3-Embedding-0.6B on CPU)
- rerank (bge-reranker-v2-m3 on CPU)

### Model storage

| Source | Where | Persistence |
|--------|-------|-------------|
| `hf://<org>/<repo>` + `files:` | Model cache (CephFS RWX, 300Gi) | Persistent, survives restarts |
| `https://…/<file>.gguf` | Init container `curl`s into shared cache | Persistent, survives restarts |
| `<org>/<repo>` (bare HF id) | vLLM entrypoint pulls to shared cache | Persistent |
| `pvc://<claim>/<path>.gguf` | Mount read-only | You staged it |

The shared cache (`llmkube-model-cache`, CephFS RWX) is 300Gi. With
it disabled, downloads fall back to `emptyDir` and re-pull on every
restart — this must stay enabled.

## llmKube GPU Orchestration

llmKube manages GPU model serving via K8s CRDs. It handles:
- Model loading/unloading (GPU memory management)
- GPU resource allocation (which model runs on which node)
- Health checking (is the model responding?)
- Version updates (hot-swap models without pod restarts)

### Namespace Allocation

| Namespace | Purpose |
|-----------|---------|
| `llm` | LLM infrastructure (LiteLLM, llmKube, ModelRouter, ToolHive) |
| `ai` | AI agents (OpenClaw, OpenWebUI, Dispatch) |

### Model Lifecycle

Each model is two CRDs:
1. **Model** — where weights come from + hardware target
2. **InferenceService** — the serving pod (runtime args, GPU, probes)

CRDs are cluster-wide, so each model's two CRs live in the folder of
the **app that consumes it**, not under `llmkube/`.

### CPU Models

Single-replica InferenceServices on CPU with `--flash-attn on` and
`--load-mode mmap`:
- `embed`: Qwen3-Embedding-0.6B (3 replicas, pooled in LiteLLM)
- `memini-rerank`: bge-reranker-v2-m3 (3 replicas, pooled as `rerank`)

## Migration History

### From talos-mixed (single cluster) to talos-home-ops (multi-cluster)

The AI stack was originally deployed on the single `talos-mixed` cluster.
With the multi-cluster split:

| Cluster | AI Workloads |
|---------|--------------|
| main | LiteLLM, llmKube, OpenClaw, memini, ToolHive, all GPU models |
| utility | None (infra, home automation, observability only) |
| test | None (experiments, CI only) |

The DGX Spark nodes, RTX 3090, and all AI workloads are on the main
cluster. This is because:
1. AI workloads are main-cluster by design (most compute-intensive)
2. GPU hardware is the most expensive — it serves the highest-value workloads
3. The main cluster has the most resources (512GB RAM, DGX Spark, RTX 3090)

## Out of Scope (Not Done, and Why)

### Multi-Node GPU Clustering (NCCL)

The two Spark nodes are DAC-cabled for NCCL inter-node communication,
but multi-node NCCL training/inference is not yet enabled. The fabric
ports have IPs (10.20.0.x/24, 10.20.1.x/24) and MTU 9000.

**Why not yet:** Current workload (one model on one Spark node) doesn't
benefit from NCCL. Multi-node would require:
- NCCL environment variables on the InferenceService
- GPU memory split across nodes (reducing per-node capacity)
- More complex failure modes (which are already handled by llmKube's
  swap/reclaim on a single node)

It's a "nice to have" that becomes necessary when the model can't fit on
a single Spark node. Until then, it's complexity without ROI.

### Intel iGPU Model Serving

MS-01 and NUC nodes have Intel iGPUs that could theoretically run small
models. They are not currently used for this.

**Why not:** The iGPU has limited memory (shared with CPU) and no
dedicated GPU compute units. It would be slower than the RTX 3090 or
GB10 Blackwell. Intel iGPU model serving is documented in the
`components/gpu` ResourceClaimTemplate but no model uses it today.

## References

- [llmKube README](../../kubernetes/apps/base/llm/llmkube/README.md) — complete model orchestration docs
- [Talos DGX schematic](../../talos/topf/main/schematics/dgx.yaml) — kernel config for Spark nodes
- [nvidia-pool.yaml](../../kubernetes/apps/base/llm/litellm/nvidia-pool.yaml) — RTX 3090 ModelPool config
- [OpenClaw config](../../kubernetes/apps/base/llm/openclaw/configmap.yaml) — model aliases and policy
