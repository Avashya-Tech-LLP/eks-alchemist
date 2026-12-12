# blueprints/training/pytorch-distributed-efa

An end to end GPU training stack on EKS: a Kubeflow Trainer v2 `TrainJob` running `torchrun` distributed data parallel (DDP) training across multiple nodes, with EFA (Elastic Fabric Adapter) enabled networking so NCCL traffic bypasses TCP/IP, FSx for Lustre for training data and checkpoints, and Prometheus, Grafana and the DCGM exporter for GPU monitoring.

## What this blueprint creates

| Layer | Module or resource | What it provides |
|---|---|---|
| Network | `modules/vpc` | VPC, public and private subnets, NAT, VPC endpoints |
| Cluster | `modules/eks-cluster` | EKS control plane, system node group, OIDC provider, core EKS managed add-ons (vpc-cni, kube-proxy, coredns, ebs-csi) |
| GPU | `modules/gpu-operator` | NVIDIA GPU Operator (drivers, container toolkit, device plugin) |
| Storage | `modules/storage/fsx-lustre` | FSx for Lustre file system and the `aws-fsx-csi-driver` EKS managed add-on |
| Observability | `modules/observability` | kube-prometheus-stack, DCGM exporter, starter GPU dashboards |
| Training nodes | Blueprint resources | EFA enabled managed node group in one subnet, cluster placement group, self referencing EFA security group rule, AWS EFA Kubernetes device plugin |
| Training orchestration | Blueprint resources | Kubeflow Trainer v2 (Helm chart, includes the `torch-distributed` ClusterTrainingRuntime) and the MPI Operator (for the NCCL smoke test) |

EFA only works inside a single Availability Zone and subnet, so the training node group and the FSx file system both use `module.vpc.private_subnet_ids[0]`. The first entry of `azs` is the AZ all training capacity lands in.

The training nodes are an EKS managed node group built from a custom launch template (several EFA network interfaces, one subnet, a cluster placement group). This is the AWS documented pattern for EFA on EKS. It is deliberately not a Karpenter `NodePool`, so this blueprint does not install Karpenter.

Components that exist as EKS managed add-ons are installed as add-ons. The rest (GPU Operator, EFA device plugin, Trainer, MPI Operator, kube-prometheus-stack) are installed with Helm or pinned manifests.

## Prerequisites

* An AWS account with quota for the instance family you choose in the target Region. The default `g5.8xlarge` has 1 GPU and 1 EFA interface per node. Large scale training needs `p4d`, `p4de` or `p5` instances, usually through a capacity reservation (see [docs/cost-guidance.md](../../../docs/cost-guidance.md)).
* Terraform >= 1.15.0, the AWS CLI, `kubectl`, and `helm` installed locally.
* AWS credentials that can create VPCs, EKS clusters, IAM roles, FSx file systems and EC2 node groups.
* Outbound internet access from the private subnets (provided by the VPC module's NAT). The Trainer chart's post install job downloads `kubectl` at runtime.

## 1. Configure

Create a `terraform.tfvars` file in this directory (it is git ignored; never commit it):

```hcl
name   = "train-demo"
region = "us-east-1"
azs    = ["us-east-1a", "us-east-1b"]

# Defaults shown for reference: 2 x g5.8xlarge, 1 EFA interface each.
# instance_type       = "g5.8xlarge"
# efa_interface_count = 1
# desired_size        = 2
```

Pass the Grafana password through the environment so it never lands in a file:

```bash
export TF_VAR_grafana_admin_password="choose-a-strong-password"
```

## 2. Provision

```bash
terraform init
terraform plan
terraform apply
```

This creates real AWS resources and incurs cost until you destroy them. Expect the apply to take a while (EKS control plane, node groups, FSx file system).

Connect `kubectl`:

```bash
aws eks update-kubeconfig --region <your-region> --name "$(terraform output -raw cluster_name)"
kubectl get nodes
```

Use the `region` you set in `terraform.tfvars`. Confirm the EFA training nodes are Ready and advertise the EFA and GPU resources:

```bash
kubectl get nodes -l eks-alchemist.io/node-pool=efa-training
kubectl describe nodes -l eks-alchemist.io/node-pool=efa-training | grep -E "nvidia.com/gpu|vpc.amazonaws.com/efa"
```

## 3. Validate EFA with the NCCL smoke test

Run this before trusting a long training job. It uses an `MPIJob` that runs the nccl-tests `all_reduce_perf` benchmark across the EFA nodes.

```bash
kubectl apply -f examples/nccl-test-mpijob.yaml
kubectl logs -f job/nccl-efa-test-launcher
```

Read the header of `examples/nccl-test-mpijob.yaml` first: confirm the container image reference, and scale `nvidia.com/gpu`, `vpc.amazonaws.com/efa` and `hugepages-2Mi` to your instance type. Look for `NET/OFI` or `Selected provider is efa` in the NCCL output. If NCCL falls back to `NET/Socket`, EFA is not being used.

Clean up the test:

```bash
kubectl delete -f examples/nccl-test-mpijob.yaml
```

## 4. Attach FSx for Lustre

Fill in the real values in `examples/fsx-storageclass-and-pvc.yaml` and apply it:

```bash
terraform output -raw fsx_file_system_id
terraform output -raw fsx_file_system_dns_name
terraform output -raw fsx_mount_name
kubectl apply -f examples/fsx-storageclass-and-pvc.yaml
kubectl get pvc fsx-pvc
```

## 5. Submit the training job

`examples/trainjob-ddp.yaml` is a Kubeflow Trainer v2 `TrainJob` that references the `torch-distributed` ClusterTrainingRuntime. It is a template: replace the image and the placeholder `/workspace/train.py` with your own training code, and keep `numProcPerNode` equal to the GPUs per node.

```bash
kubectl get clustertrainingruntime torch-distributed
kubectl apply -f examples/trainjob-ddp.yaml
kubectl get trainjob pytorch-ddp-efa-training
kubectl get pods -l jobset.sigs.k8s.io/jobset-name=pytorch-ddp-efa-training
kubectl logs -f -l jobset.sigs.k8s.io/jobset-name=pytorch-ddp-efa-training
```

Checkpoints written to `/checkpoints` land on FSx for Lustre, so a restarted job can resume. Training workloads are not part of Terraform state by design.

## 6. Watch GPU utilization

```bash
kubectl -n monitoring port-forward svc/$(kubectl -n monitoring get svc -o name | grep grafana | head -1 | cut -d/ -f2) 3000:80
```

Open http://localhost:3000 and log in as `admin` with the value of `grafana_admin_password`. The starter dashboards show GPU utilization and node capacity.

## 7. Tear down

Delete the workloads first, then the infrastructure:

```bash
kubectl delete -f examples/trainjob-ddp.yaml --ignore-not-found
kubectl delete -f examples/fsx-storageclass-and-pvc.yaml --ignore-not-found
terraform destroy
```

## Inputs

| Name | Type | Description | Default |
|---|---|---|---|
| `name` | `string` | Name prefix applied to every resource created by this blueprint. | n/a |
| `region` | `string` | AWS Region to deploy into. Pick a Region with the GPU capacity you need. | `"us-east-1"` |
| `vpc_cidr` | `string` | IPv4 CIDR block for the VPC. | `"10.0.0.0/16"` |
| `azs` | `list(string)` | Availability Zones for the VPC subnets. `azs[0]` is where all training capacity lands. | n/a |
| `kubernetes_version` | `string` | Kubernetes version for the EKS control plane and the AL2023 accelerated AMI lookup. | `"1.36"` |
| `instance_type` | `string` | EC2 instance type for the EFA training node group. | `"g5.8xlarge"` |
| `efa_interface_count` | `number` | EFA network interfaces per node. Must match the instance type (1 for g5.8xlarge, 4 for p4d, 32 for p5). | `1` |
| `desired_size` | `number` | Desired number of training nodes. | `2` |
| `min_size` | `number` | Minimum number of training nodes. | `2` |
| `max_size` | `number` | Maximum number of training nodes. | `4` |
| `cluster_service_ipv4_cidr` | `string` | Service IPv4 CIDR of the EKS cluster, needed by the AL2023 nodeadm user data. | `"172.20.0.0/16"` |
| `fsx_storage_capacity` | `number` | FSx for Lustre capacity in GiB. 1200 or a multiple of 2400 for PERSISTENT_2. | `1200` |
| `trainer_chart_version` | `string` | Kubeflow Trainer v2 Helm chart version. | `"2.4.0"` |
| `mpi_operator_version` | `string` | MPI Operator release tag (needs an `mpi-operator.yaml` release asset). | `"v0.8.2"` |
| `grafana_admin_password` | `string` | Grafana admin password. Sensitive, required. | n/a |
| `tags` | `map(string)` | Tags merged into every resource. | `{}` |

## Outputs

| Name | Description |
|---|---|
| `cluster_name` | Name of the EKS cluster. |
| `cluster_endpoint` | API server endpoint of the EKS cluster. |
| `vpc_id` | ID of the VPC. |
| `training_subnet_id` | The single private subnet the EFA nodes and FSx file system share. |
| `efa_security_group_id` | Security group on EFA interfaces, with the self referencing allow all rule EFA requires. |
| `placement_group_name` | Cluster placement group the training nodes launch into. |
| `training_node_group_name` | Name of the EFA enabled managed node group. |
| `training_node_iam_role_arn` | IAM role assumed by the training node instances. |
| `fsx_file_system_id` | FSx for Lustre file system ID (the PV `volumeHandle`). |
| `fsx_file_system_dns_name` | DNS name used to mount the file system. |
| `fsx_mount_name` | Mount name for the Lustre client and the PV `volumeAttributes.mountname`. |
| `observability_namespace` | Namespace of Prometheus, Grafana and the DCGM exporter. |
| `trainer_release_name` | Name of the Kubeflow Trainer Helm release. |
| `mpi_operator_manifest_count` | Number of manifest documents applied from the MPI Operator release. |

## Status

Static validation (`terraform fmt`, `init`, `validate`) passes on the latest provider versions, and the example `TrainJob` is checked against the Trainer 2.4.0 CRD schema. The full walkthrough above has not been exercised end to end against a live AWS account since the provider and component versions were refreshed. Run it in a sandbox account first and report anything that needs fixing.
