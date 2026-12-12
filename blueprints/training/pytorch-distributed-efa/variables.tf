variable "name" {
  type        = string
  description = "Name prefix applied to every resource created by this blueprint, e.g. \"$${var.name}-vpc\", \"$${var.name}-efa-training\"."
}

variable "region" {
  type        = string
  description = "AWS region to deploy into. Pick a region with the GPU capacity you need (EFA capable instances are not available in every region/AZ)."
  default     = "us-east-1"
}

variable "vpc_cidr" {
  type        = string
  description = "IPv4 CIDR block for the VPC created by the vpc module."
  default     = "10.0.0.0/16"
}

variable "azs" {
  type        = list(string)
  description = "Availability zones to spread the VPC's subnets across. The EFA training node group and the FSx for Lustre file system both pin to a single subnet (module.vpc.private_subnet_ids[0]), so azs[0] is effectively the AZ all training capacity and storage lives in; the remaining AZs only host the system node group's spread and general VPC subnets."
}

variable "kubernetes_version" {
  type        = string
  description = "Kubernetes version for the EKS control plane, and the version segment used to resolve the EKS AL2023 accelerated AMI via SSM."
  default     = "1.36"
}

variable "instance_type" {
  type        = string
  description = "EC2 instance type for the EFA enabled training node group. Defaults to g5.8xlarge, which supports 1 EFA interface and is realistically available in most accounts without a capacity reservation. For real large scale multi node training, change this to p4d.24xlarge (set efa_interface_count = 4) or p5.48xlarge (set efa_interface_count = 32)."
  default     = "g5.8xlarge"
}

variable "efa_interface_count" {
  type        = number
  description = "Number of EFA capable Elastic Network Interfaces to attach to each training node. Must match the instance type: 1 for g5.8xlarge/g5.12xlarge, 4 for p4d.24xlarge/p4de.24xlarge, 32 for p5.48xlarge. Setting this higher than the instance type supports will fail node launch."
  default     = 1
}

variable "desired_size" {
  type        = number
  description = "Desired number of nodes in the EFA training managed node group."
  default     = 2
}

variable "min_size" {
  type        = number
  description = "Minimum number of nodes in the EFA training managed node group."
  default     = 2
}

variable "max_size" {
  type        = number
  description = "Maximum number of nodes in the EFA training managed node group."
  default     = 4
}

variable "cluster_service_ipv4_cidr" {
  type        = string
  description = "Service IPv4 CIDR of the EKS cluster (the range kube-proxy and CoreDNS use for ClusterIPs), required by the AL2023 nodeadm NodeConfig user data on the EFA node group's custom launch template. EKS auto assigns this at cluster creation (usually 172.20.0.0/16 unless it overlaps var.vpc_cidr, in which case AWS picks 10.100.0.0/16). Verify the actual value with `aws eks describe-cluster --name <cluster_name> --query cluster.kubernetesNetworkConfig.serviceIpv4Cidr` after the first apply and adjust if it does not match this default."
  default     = "172.20.0.0/16"
}

variable "fsx_storage_capacity" {
  type        = number
  description = "Storage capacity of the FSx for Lustre file system, in GiB. Must be 1200 or a multiple of 2400 for the PERSISTENT_2 deployment type this blueprint uses."
  default     = 1200
}

variable "trainer_chart_version" {
  type        = string
  description = "Version of the Kubeflow Trainer v2 Helm chart (oci://ghcr.io/kubeflow/charts/kubeflow-trainer) to install. Provides the TrainJob CRD and the torch-distributed ClusterTrainingRuntime."
  default     = "2.4.0"
}

variable "mpi_operator_version" {
  type        = string
  description = "Release tag of the Kubeflow MPI Operator to install (MPIJob kubeflow.org/v2beta1), used by the NCCL smoke test. Must be a tag under https://github.com/kubeflow/mpi-operator/releases that publishes an mpi-operator.yaml asset."
  default     = "v0.8.2"
}

variable "grafana_admin_password" {
  type        = string
  description = "Admin password for the Grafana instance installed by the observability module. Sensitive, required, no default so no weak default password ever ships."
  sensitive   = true
}

variable "tags" {
  type        = map(string)
  description = "Tags merged into every resource created by this blueprint and passed through to every composed module."
  default     = {}
}
