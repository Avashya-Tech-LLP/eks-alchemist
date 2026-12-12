# Quickstart

This is the entry point for going from an empty AWS account to a running training job or a running inference endpoint on eks-alchemist. It covers the shared infrastructure steps only. Once your chosen blueprint's cluster is up, each blueprint's own README has the detailed workload level walkthrough (submitting a training job, calling an inference endpoint, and so on).

## Prerequisites

* An AWS account with GPU instance quota in your target region for the instance family your chosen blueprint uses (for example P4d/P5 for the training blueprint). GPU quota increases can take time to be approved, so request this before you plan to start.
* Terraform >= 1.15
* `kubectl`
* `helm`
* An AWS CLI profile with credentials that can create VPCs, EKS clusters, IAM roles, and the other resources each module provisions

## 1. Clone the repo

```bash
git clone https://github.com/Avashya-Tech-LLP/eks-alchemist.git
cd eks-alchemist
```

## 2. Pick a blueprint

Two blueprints are available in v1:

* `blueprints/training/pytorch-distributed-efa`: Kubeflow Trainer (v2) TrainJob training with EFA enabled multi-node GPU networking.
* `blueprints/inference/kserve-vllm`: KServe serving an LLM via its vLLM backed HuggingFace runtime, autoscaled with KEDA.

Change into the blueprint directory you want:

```bash
cd blueprints/training/pytorch-distributed-efa
# or
cd blueprints/inference/kserve-vllm
```

## 3. Provision the infrastructure

Review the blueprint's own `README.md` and `variables.tf` first, since you will need to supply values such as region and any instance type overrides. Then:

```bash
terraform init
terraform apply
```

This provisions real AWS resources, including a VPC, an EKS cluster, GPU capable node groups, and the supporting Karpenter, GPU Operator, storage, and observability infrastructure, and it will incur real AWS cost for as long as those resources exist. You need to run this yourself against your own AWS account; it has not been run for you as part of this documentation.

`terraform apply` on a full blueprint can take a meaningful amount of time, largely for EKS control plane and node group provisioning, so expect to wait before the cluster is ready.

## 4. Connect kubectl to the new cluster

Once `terraform apply` finishes, use the `aws_region` and `cluster_name` values from your Terraform variables (or the `cluster_name` output) to update your local kubeconfig:

```bash
aws eks update-kubeconfig --region <your-region> --name <cluster_name>
```

Confirm you can reach the cluster:

```bash
kubectl get nodes
```

## 5. Follow the blueprint's own README for the workload

The infrastructure is now ready, but the actual AI workload is not part of Terraform state by design (see [CONVENTIONS.md](../CONVENTIONS.md); ephemeral workloads stay out of Terraform). From here, go back to the blueprint directory's own `README.md` for the detailed, blueprint specific walkthrough:

* For `pytorch-distributed-efa`, this covers running an NCCL test to validate EFA connectivity first, then submitting the actual `TrainJob`.
* For `kserve-vllm`, this covers applying the `InferenceService` example and sending a request to the resulting endpoint.

This quickstart only gets you to a ready cluster.

## 6. Tear down

When you are done, destroy the infrastructure to stop incurring cost:

```bash
terraform destroy
```

Run this from the same blueprint directory you applied from. Delete any workload level Kubernetes objects you created via `kubectl apply` first if you want a clean teardown, though `terraform destroy` removing the underlying node groups and cluster will remove them regardless.
