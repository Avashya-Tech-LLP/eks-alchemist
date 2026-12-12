<div align="center">

<img src="docs/images/banner.svg" alt="eks-alchemist: Terraform modules and blueprints for GPU training and inference on Amazon EKS" width="100%">

<br>

[![Terraform CI](https://github.com/Avashya-Tech-LLP/eks-alchemist/actions/workflows/terraform-ci.yml/badge.svg)](https://github.com/Avashya-Tech-LLP/eks-alchemist/actions/workflows/terraform-ci.yml)
[![License](https://img.shields.io/badge/license-Apache%202.0-blue.svg)](LICENSE)
[![Terraform](https://img.shields.io/badge/terraform-%E2%89%A5%201.15-844FBA.svg?logo=terraform&logoColor=white)](https://developer.hashicorp.com/terraform)
[![AWS provider](https://img.shields.io/badge/aws%20provider-6.x-FF9900.svg?logo=amazonaws&logoColor=white)](https://registry.terraform.io/providers/hashicorp/aws/latest)
[![Kubernetes](https://img.shields.io/badge/EKS%20Kubernetes-1.36-326CE5.svg?logo=kubernetes&logoColor=white)](https://docs.aws.amazon.com/eks/latest/userguide/kubernetes-versions.html)
[![Status](https://img.shields.io/badge/status-preview-orange.svg)](#project-status)
[![PRs welcome](https://img.shields.io/badge/PRs-welcome-brightgreen.svg)](CONTRIBUTING.md)

**Reusable AWS Terraform modules and two complete, documented blueprints for running GPU training and LLM inference on Amazon EKS.**

[Architecture](#architecture) · [Quickstart](#quickstart) · [What is included](#what-is-included) · [Versions](#component-versions) · [Docs](#documentation) · [Roadmap](#roadmap) · [Contributing](#contributing)

</div>

---

## Why eks-alchemist

Standing up a GPU platform on EKS means stitching together a dozen moving parts: networking, node autoscaling, GPU drivers, EFA, storage, a training operator, a serving stack, autoscaling signals and monitoring. Most reference repos give you a pile of Helm values and leave the integration to you.

eks-alchemist is the opposite trade: **fewer blueprints, each one complete.**

| | |
|---|---|
| **Two end to end blueprints** | Distributed PyTorch training over EFA, and LLM serving with KServe and vLLM. Each has a full walkthrough from `terraform apply` to a running workload and back to `terraform destroy`. |
| **Managed add-ons first** | Where EKS offers a managed add-on (CSI drivers, cert-manager, core networking), the repo uses it instead of a Helm chart, so AWS owns version compatibility and upgrades. |
| **Clean layering** | AWS infrastructure lives in provider free `modules/`. Real providers are configured only in `blueprints/`, so the Kubernetes layer can later move to other clusters. |
| **Reproducible and pinned** | Every chart and manifest version is pinned, provider lock files are committed, and CI runs `fmt`, `init`, `validate` and `tflint` on every module and blueprint. |
| **Honest scope** | Workloads stay out of Terraform state. Costs, limits and what has and has not been validated live are stated plainly. See [Project status](#project-status). |

Who it is for: platform teams who already run Terraform and Kubernetes and want a credible, readable starting point for GPU training and inference on EKS, not a closed one command product.

---

## Architecture

<p align="center">
  <a href="docs/images/architecture.svg"><img src="docs/images/architecture.svg" alt="eks-alchemist reference architecture: VPC, EKS cluster with managed add-ons, system nodes, Karpenter inference GPU nodes, EFA training nodes, FSx for Lustre, and supporting AWS services" width="100%"></a>
</p>

<sub>Click the diagram to open it full size. Green chips are EKS managed add-ons, blue are Helm releases, orange are manifests or custom resources, purple are AWS resources.</sub>

### How a training job runs

```mermaid
flowchart LR
    A[kubectl apply TrainJob] --> B[Kubeflow Trainer controller]
    B --> C[JobSet creates one pod per node]
    C --> D[EFA training nodes in one AZ]
    D --> E[torchrun rendezvous via PET_* env]
    E --> F[NCCL over EFA between nodes]
    F --> G[(FSx for Lustre checkpoints)]
    D --> H[DCGM exporter]
    H --> I[Prometheus and Grafana]
```

### How an inference request runs

```mermaid
flowchart LR
    U[Client] --> G[Kourier gateway or ALB]
    G --> K[Knative Serving]
    K --> P[KServe predictor with vLLM]
    P --> M[(Model from Hugging Face or S3)]
    P --> D[DCGM exporter]
    D --> PR[Prometheus]
    PR --> KE[KEDA ScaledObject]
    KE -->|scale 0 to N| P
    KE -->|pending pods| KP[Karpenter]
    KP -->|launch GPU node| P
```

---

## Quickstart

> **Cost warning.** These blueprints create real AWS resources (EKS control plane, NAT gateways, GPU instances, FSx). They cost money for as long as they exist. Always run `terraform destroy` when you are done.

**Prerequisites:** Terraform 1.15 or newer, AWS CLI, `kubectl`, `helm`, and AWS credentials that can create VPCs, EKS clusters, IAM roles and EC2 instances. GPU instance quota in your Region is required before you apply.

```bash
git clone https://github.com/Avashya-Tech-LLP/eks-alchemist.git
cd eks-alchemist
```

<table>
<tr>
<td width="50%" valign="top">

**Inference: serve an LLM**

```bash
cd blueprints/inference/kserve-vllm
cat > terraform.tfvars <<'EOF'
name   = "infer-demo"
region = "us-east-1"
azs    = ["us-east-1a", "us-east-1b"]
single_nat_gateway = true
EOF
export TF_VAR_grafana_admin_password="change-me"

terraform init && terraform apply

aws eks update-kubeconfig \
  --region us-east-1 \
  --name "$(terraform output -raw cluster_name)"
kubectl apply -f examples/inferenceservice-vllm.yaml
```

Full walkthrough: [`kserve-vllm` README](blueprints/inference/kserve-vllm/README.md)

</td>
<td width="50%" valign="top">

**Training: multi node PyTorch over EFA**

```bash
cd blueprints/training/pytorch-distributed-efa
cat > terraform.tfvars <<'EOF'
name   = "train-demo"
region = "us-east-1"
azs    = ["us-east-1a", "us-east-1b"]
EOF
export TF_VAR_grafana_admin_password="change-me"

terraform init && terraform apply

aws eks update-kubeconfig \
  --region us-east-1 \
  --name "$(terraform output -raw cluster_name)"
kubectl apply -f examples/nccl-test-mpijob.yaml
```

Full walkthrough: [`pytorch-distributed-efa` README](blueprints/training/pytorch-distributed-efa/README.md)

</td>
</tr>
</table>

Prefer the shared path first? [docs/quickstart.md](docs/quickstart.md) covers everything up to a ready cluster.

---

## What is included

### Blueprints

| Blueprint | What you get | Status |
|---|---|---|
| [`training/pytorch-distributed-efa`](blueprints/training/pytorch-distributed-efa) | Multi node `torchrun` DDP with Kubeflow Trainer v2 `TrainJob`, EFA networking, FSx for Lustre checkpoints, NCCL smoke test, GPU dashboards | Available |
| [`inference/kserve-vllm`](blueprints/inference/kserve-vllm) | KServe `InferenceService` on the vLLM backed `huggingface` runtime, Knative scale to zero, KEDA GPU autoscaling, Karpenter GPU nodes, internal Kourier gateway | Available |
| `training/mpi-horovod`, `training/ray-train` | MPIJob and Ray Train paths | Planned |
| `inference/triton-multi-framework`, `ray-serve`, `diffusion-serving`, `speech-streaming`, `batch-scoring` | Broader model coverage | Planned |

### Modules

Reusable, AWS specific, and provider free: modules never configure providers themselves.

| Module | Purpose | EKS managed add-on used |
|---|---|---|
| [`vpc`](modules/vpc) | VPC, public and private subnets, NAT, S3 gateway and ECR, STS endpoints | n/a |
| [`eks-cluster`](modules/eks-cluster) | EKS control plane, system node group, OIDC provider, KMS secrets encryption | `vpc-cni`, `kube-proxy`, `coredns`, `aws-ebs-csi-driver` |
| [`karpenter`](modules/karpenter) | Karpenter controller, IAM, interruption queue (NodePools live in the blueprint) | n/a (no add-on exists) |
| [`gpu-operator`](modules/gpu-operator) | NVIDIA GPU Operator with optional time slicing | n/a (no add-on exists) |
| [`storage/fsx-lustre`](modules/storage/fsx-lustre) | FSx for Lustre file system, security group, IRSA role | `aws-fsx-csi-driver` |
| [`storage/s3-mountpoint`](modules/storage/s3-mountpoint) | Mountpoint for Amazon S3 CSI driver scoped to one bucket | `aws-mountpoint-s3-csi-driver` |
| [`observability`](modules/observability) | kube-prometheus-stack, DCGM exporter, starter GPU dashboards | n/a (no add-on for the full stack) |

### Design principles

1. **Use EKS managed add-ons wherever one exists.** AWS tracks compatibility with your Kubernetes version. Helm is used only when no add-on is available.
2. **Providers are configured in one place.** Only blueprints set up `aws`, `helm`, `kubernetes` and `kubectl` providers, wired to the cluster module outputs. See [CONVENTIONS.md](CONVENTIONS.md).
3. **Infrastructure is Terraform, workloads are YAML.** Training jobs and inference services are plain files under `examples/`, applied with `kubectl`, so ephemeral work never lands in Terraform state.
4. **Least privilege per component.** Each controller gets its own IRSA role with a scoped policy, reconciled against the upstream policy of the pinned version.
5. **Secure defaults.** IMDSv2 required, no public model endpoint, secrets passed through the environment, `*.tfvars` and state git ignored.

---

## Component versions

Pinned and refreshed on **2026-12-13**. Bump them deliberately and re-run validation.

| Component | Version | Installed as |
|---|---|---|
| Terraform | `>= 1.15.0` | n/a |
| `hashicorp/aws` provider | `~> 6.0` (6.75 locked) | n/a |
| `hashicorp/helm` provider | `~> 3.0` (3.3 locked) | n/a |
| `hashicorp/kubernetes` provider | `~> 3.0` (3.6 locked) | n/a |
| `alekc/kubectl` provider | `~> 3.0` | n/a |
| Kubernetes (EKS) | `1.36` default | EKS |
| EKS add-ons | EKS default version per cluster | Managed add-on |
| Karpenter | `1.15.4` | Helm |
| NVIDIA GPU Operator | `v26.7.3` | Helm |
| AWS EFA device plugin | `v0.5.35` | Helm |
| Kubeflow Trainer | `2.4.0` | Helm (OCI) |
| MPI Operator | `v0.8.2` | Release manifest |
| KServe | `v0.21.0` | Helm (OCI) |
| Knative Serving and Kourier | `knative-v1.24.2` | Release manifests |
| KEDA | `2.21.1` | Helm |
| AWS Load Balancer Controller | `3.7.1` | Helm |
| kube-prometheus-stack | `96.2.1` | Helm |
| DCGM exporter | `4.10.0` | Helm |

---

## What costs money

| Item | Notes |
|---|---|
| EKS control plane | 0.10 USD per hour per cluster. Clusters on a version in extended support cost more, so keep `kubernetes_version` current. |
| NAT gateways | 0.045 USD per hour each plus data processing. Use `single_nat_gateway = true` for development. |
| GPU instances | The dominant cost. Karpenter removes idle inference nodes. Training nodes are a managed node group, so set `min_size` and `desired_size` to 0 when you are not training. |
| FSx for Lustre | Billed for provisioned capacity while it exists. |
| Load balancers and EBS | Created on demand and for Prometheus storage. |

Spot versus On Demand, consolidation policy and capacity reservations are covered in [docs/cost-guidance.md](docs/cost-guidance.md).

---

## Repository layout

```
eks-alchemist/
├── modules/                       # Reusable AWS modules, never configure providers
│   ├── vpc/
│   ├── eks-cluster/
│   ├── karpenter/
│   ├── gpu-operator/
│   ├── observability/
│   └── storage/
│       ├── fsx-lustre/
│       └── s3-mountpoint/
├── blueprints/                    # Composed stacks, configure real providers
│   ├── training/pytorch-distributed-efa/
│   └── inference/kserve-vllm/
├── docs/
│   ├── architecture.md
│   ├── quickstart.md
│   ├── cost-guidance.md
│   ├── model-coverage.md
│   └── images/                    # Architecture diagram and banner (SVG)
├── test/                          # Manual validation flow
├── .github/                       # CI, issue and pull request templates, Dependabot
├── CONVENTIONS.md  CONTRIBUTING.md  ROADMAP.md  SECURITY.md  CODE_OF_CONDUCT.md  LICENSE
└── README.md
```

---

## Documentation

| Document | What it covers |
|---|---|
| [docs/quickstart.md](docs/quickstart.md) | From an empty account to a ready cluster |
| [docs/architecture.md](docs/architecture.md) | The two layers, composition, the training and inference paths in depth |
| [docs/cost-guidance.md](docs/cost-guidance.md) | Spot, consolidation, capacity reservations and Capacity Blocks |
| [docs/model-coverage.md](docs/model-coverage.md) | Which model types fit which blueprint, and what is planned |
| [CONVENTIONS.md](CONVENTIONS.md) | File structure, naming, variable contracts, provider pattern |
| [test/README.md](test/README.md) | The manual validation flow and its limits |

---

## How it compares

| Project | Scope | How eks-alchemist differs |
|---|---|---|
| [awslabs/ai-on-eks](https://github.com/awslabs/ai-on-eks) | Broad catalog: Ray, JARK, Kubeflow, Triton, vLLM, Trainium, Inferentia and more | Fewer blueprints on purpose, each with a deeper walkthrough, and a strict split between reusable AWS modules and Kubernetes blueprints |
| [awslabs/data-on-eks](https://github.com/awslabs/data-on-eks) | Data engineering (Spark, Flink, Kafka, Airflow) | Different domain. eks-alchemist is only AI training and inference |
| [aws-ia/terraform-aws-eks-blueprints](https://github.com/aws-ia/terraform-aws-eks-blueprints) | General EKS provisioning and add-ons pattern | A generic foundation. eks-alchemist is purpose built for GPU workloads and ships the workload layer too |
| [Kubeflow](https://github.com/kubeflow/kubeflow) | MLOps platform: Trainer, Katib, Pipelines | Kubeflow Trainer is what the training blueprint installs. eks-alchemist provisions the AWS side Kubeflow does not |

---

## Project status

**Preview (v0.x).** Read this before you run anything.

* Every module and blueprint passes `terraform fmt`, `init` and `validate` on the latest provider versions, and CI repeats this on every push and pull request. There is no `plan` or `apply` in CI.
* The example workload manifests are checked against the CRD schemas of the pinned releases (`TrainJob` from the Trainer 2.4.0 chart, `InferenceService` from the KServe 0.21 CRDs).
* IAM policies for Karpenter and the AWS Load Balancer Controller were reconciled with the upstream policies of the pinned versions.
* **The full walkthroughs have not been exercised end to end against a live AWS account since the component versions were refreshed.** Run them in a sandbox account first. Please open an issue for anything that needs fixing, with your Terraform and provider versions.

---

## Roadmap

Next up, in rough priority order: Triton multi framework inference, Ray Serve and Ray Train, MPI/Horovod training, diffusion and speech serving, batch scoring, a vector database module, a feature store module, an automated integration test harness, and a cost and FinOps guardrail module (idle GPU shutdown, per workload cost attribution). Details and rationale: [ROADMAP.md](ROADMAP.md).

---

## Contributing

Contributions of new blueprints, module improvements and documentation fixes are welcome.

1. Open an issue first for a new blueprint or a significant module change. [CONTRIBUTING.md](CONTRIBUTING.md) explains what to include.
2. Follow [CONVENTIONS.md](CONVENTIONS.md).
3. Run `terraform fmt -check -recursive`, `terraform init -backend=false`, `terraform validate` and `tflint` in every directory you changed.
4. Every blueprint needs a README with a complete end to end walkthrough.

Please read the [Code of Conduct](CODE_OF_CONDUCT.md). Report security issues privately as described in [SECURITY.md](SECURITY.md), not in public issues.

---

## License

Apache License 2.0. See [LICENSE](LICENSE).

Maintained by [Avashya Tech LLP](https://github.com/Avashya-Tech-LLP). If this saves you time, a star helps others find it.
