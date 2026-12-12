# Cost guidance

GPU capacity is the dominant cost line in any cluster built from this catalog. This document collects practical guidance on managing that cost with the tools already wired into eks-alchemist's modules. It is guidance, not an automated guardrail; see the closing note below for what is still missing in v1.

## Spot versus on demand: training and inference behave differently

* Training jobs, especially long running distributed training with checkpointing to FSx for Lustre or S3, tolerate spot interruption reasonably well as long as restart policies and checkpoint frequency are set correctly. Spot is generally the better default for training node pools where the workload can resume from a checkpoint.
* Inference workloads are more sensitive to spot interruption because an interrupted node means a dropped serving replica and, depending on KEDA scaling behavior, a possible latency spike while a replacement node and pod come up. For latency sensitive inference, favor on demand or reserved capacity for a baseline of replicas, and use spot selectively for burst capacity above that baseline if your workload can tolerate the risk.
* Karpenter's capacity type requirement in a `NodePool` supports mixing spot, on demand, and reserved as fallback tiers: Karpenter falls back reserved to spot to on demand depending on what is available. Set this per blueprint based on which side of the tradeoff above your workload sits on.

## Karpenter consolidation policies

Karpenter's `NodePool` disruption block controls cost driven node churn through its consolidation policy:

* `WhenEmptyOrUnderutilized` actively consolidates nodes that are empty or underutilized, which minimizes idle GPU spend but means node churn happens more often. This is a reasonable default for training node pools with bursty, on demand job submission.
* `Balanced` trades off some consolidation aggressiveness for more workload stability.
* `WhenEmpty` only consolidates fully empty nodes, which is closer to a static pool. Use this, or a static NodePool with no consolidation at all, when you need always on GPU capacity, for example a baseline of inference replicas that must not be disrupted by node churn.

Because GPU nodes are expensive per hour, a consolidation policy that is too conservative for your actual usage pattern is one of the easiest ways to overspend on this stack.

## Reserving scarce GPU capacity

For the scarcest GPU instance types, notably p4d/p4de and p5, on demand or even spot capacity is not guaranteed to be available in your target AZ at the moment Karpenter tries to provision it. No autoscaler, including Karpenter, can create capacity that does not exist in an AZ. For these instance types:

* Use On Demand Capacity Reservations (ODCR) to guarantee co located capacity ahead of time, and pair this with a cluster placement group to minimize inter node latency for distributed training.
* Use EC2 Capacity Blocks for ML when you need guaranteed capacity for a bounded, known time window rather than an open ended reservation, which is typically the more cost efficient choice for a scheduled training run.

Both mechanisms exist specifically because standard on demand purchasing does not guarantee availability for these instance families, and both should be considered mandatory rather than optional if your training blueprint run depends on p4d/p5 class capacity being available on a specific date.

## What is not built yet

This document is cost guidance, not automated cost governance. A dedicated cost and FinOps guardrail module, covering spot orchestration reporting, idle GPU shutdown, and per workload cost attribution, is tracked in [ROADMAP.md](../ROADMAP.md) as the project's headline differentiator and is not yet built in v1. Until it lands, apply the guidance above manually and monitor actual spend through your own AWS Cost Explorer or tagging based reporting.
