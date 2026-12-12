# Architecture

This document explains how the two layers of this repo, `modules/` and `blueprints/`, relate to each other, and walks through the two v1 blueprints' data and control planes.

## Two layers: infrastructure modules and Kubernetes blueprints

`modules/` contains reusable, provider agnostic AWS Terraform modules: `vpc`, `eks-cluster`, `karpenter`, `gpu-operator`, `storage/fsx-lustre`, `storage/s3-mountpoint`, and `observability`. Per [CONVENTIONS.md](../CONVENTIONS.md), a module under `modules/` never declares its own `provider "aws" {}`, `provider "helm" {}`, or `provider "kubernetes" {}` block. It only declares `required_providers` in its `versions.tf` and consumes whatever provider configuration the caller supplies. This keeps every module composable and registry publishable on its own.

`blueprints/` contains composed, opinionated stacks: `blueprints/training/pytorch-distributed-efa` and `blueprints/inference/kserve-vllm` in v1. A blueprint is where real providers get configured, using the `eks-cluster` module's outputs (`cluster_endpoint`, `cluster_certificate_authority_data`, plus an `aws_eks_cluster_auth` data source keyed on `cluster_name`) to authenticate the `kubernetes` and `helm` providers. This is also where blueprint specific objects live: Karpenter `NodePool`/`EC2NodeClass` custom resources where a blueprint uses Karpenter (GPU family and capacity type differ per blueprint, so these are not baked into the `karpenter` module itself), the EFA node group of the training blueprint, plus the CRDs and Helm releases that make the blueprint's workload actually runnable (KServe, Knative, KEDA, Kubeflow Trainer, the MPI Operator, and so on). Where a component exists as an EKS managed add-on (the FSx and S3 CSI drivers, cert-manager), the add-on is used instead of a Helm chart.

The practical effect of this split: `modules/` is the AWS infrastructure layer, and `blueprints/` is the Kubernetes level, opinionated composition layer. A future goal is for the Kubernetes level definitions inside a blueprint to be portable to a non EKS Kubernetes cluster, since they depend on Kubernetes primitives and CRDs rather than AWS APIs directly. The `modules/` layer stays intentionally AWS specific and is not part of that portability goal.

## Composition diagram

```mermaid
flowchart TD
    VPC["modules/vpc"] --> EKS["modules/eks-cluster"]
    EKS --> Karpenter["modules/karpenter"]
    EKS --> GPUOp["modules/gpu-operator"]
    EKS --> Storage["modules/storage/fsx-lustre and s3-mountpoint"]
    EKS --> Observability["modules/observability"]

    GPUOp --> Training
    Storage --> Training
    Observability --> Training

    Karpenter --> Inference["blueprints/inference/kserve-vllm"]
    GPUOp --> Inference
    Storage --> Inference
    Observability --> Inference

    Training --> TrainingCRDs["EFA managed node group, Kubeflow Trainer TrainJob"]
    Inference --> InferenceCRDs["KServe InferenceService, KEDA ScaledObject"]
```

## Training path: EFA and multi-node GPU communication

`blueprints/training/pytorch-distributed-efa` targets EFA capable instance families (P4d/P4de, P5, and select others). EFA only works within a single AZ and subnet, so the blueprint's EFA managed node group (built from a custom launch template with several EFA interfaces and a cluster placement group) pins scheduling to a single subnet and requests EFA enabled instance types, and a self referencing "allow all" security group rule permits traffic between EFA enabled nodes. The AWS EFA Kubernetes device plugin (deployed via `helm_release` from `eks-charts`) exposes EFA interfaces to Kubernetes as the allocatable resource `vpc.amazonaws.com/efa`.

On top of that node layer, Kubeflow Trainer v2 (installed from its official Helm chart) provides the `TrainJob` CRD and the `torch-distributed` `ClusterTrainingRuntime`. A `TrainJob` states the number of nodes, processes per node and per node resources, and Trainer creates the underlying JobSet. It injects the `torchrun` rendezvous settings (`PET_NNODES`, `PET_NODE_RANK`, `PET_MASTER_ADDR` and so on) so `torch.distributed`'s `c10d` backend can complete rendezvous across pods. The MPI Operator is installed as well, for the NCCL smoke test. Actual GPU to GPU communication across nodes happens over NCCL, which talks to the underlying EFA hardware through the `aws-ofi-nccl` plugin rather than the standard TCP/IP path, which is what makes multi node training performant at this instance family class. Checkpointing to FSx for Lustre (provisioned by `modules/storage/fsx-lustre`) is the standard way for a long running job to survive a spot interruption.

## Inference path: KServe, vLLM, and KEDA

`blueprints/inference/kserve-vllm` deploys KServe's `InferenceService` CRD (`kubectl_manifest`) configured with the huggingface runtime, which wraps vLLM internally for LLM serving. vLLM itself brings PagedAttention and continuous batching, and exposes an OpenAI compatible API server; the blueprint's Kubernetes Service selector must match the deployment's labels so KV cache and prefix cache session affinity work correctly. KServe sits behind Knative's networking layer, fronted on AWS by the AWS Load Balancer Controller.

Autoscaling is handled by KEDA's `ScaledObject` CRD, which defaults to scale to zero and uses the Prometheus scaler against GPU utilization metrics (sourced from DCGM Exporter, part of `modules/observability` and `modules/gpu-operator`) or queue depth metrics, creating a standard HPA under the hood. Karpenter (`modules/karpenter` plus this blueprint's own GPU `NodePool`/`EC2NodeClass`) provisions the underlying GPU nodes fast enough to back KEDA's scaling decisions.
