variable "name" {
  type        = string
  description = "Name prefix applied to every resource this blueprint creates, e.g. \"$${var.name}-vpc\", \"$${var.name}-eks\"."
}

variable "region" {
  type        = string
  description = "AWS region to deploy into."
}

variable "vpc_cidr" {
  type        = string
  description = "IPv4 CIDR block for the VPC. Public and private subnets are carved out of this block, one /24 each per AZ."
  default     = "10.0.0.0/16"
}

variable "azs" {
  type        = list(string)
  description = "Availability zones to spread the VPC's public and private subnets across. Callers control this explicitly since g5 GPU capacity availability varies by AZ."
}

variable "single_nat_gateway" {
  type        = bool
  description = "Use a single shared NAT gateway for all private subnets instead of one NAT gateway per AZ. Set to true for cost conscious dev environments; leave false (one NAT per AZ) for production resilience."
  default     = false
}

variable "kubernetes_version" {
  type        = string
  description = "Kubernetes version for the EKS control plane."
  default     = "1.36"
}

variable "system_node_instance_types" {
  type        = list(string)
  description = "Instance types for the eks-cluster module's default system managed node group (CoreDNS, kube-proxy, VPC CNI, Karpenter controller, KServe/Knative/KEDA/cert-manager controllers). Not intended for GPU workloads."
  default     = ["m6i.large"]
}

variable "gpu_instance_family" {
  type        = string
  description = "EC2 instance family Karpenter's GPU NodePool provisions from, via an instance-family requirement on the NodePool. g5 is the default: NVIDIA A10G GPUs, good price/performance for small to mid sized LLM inference."
  default     = "g5"
}

variable "capacity_type" {
  type        = string
  description = "Capacity type (\"on-demand\" or \"spot\") the GPU NodePool requests. Defaults to on-demand because inference serves live traffic and a spot interruption mid request degrades user facing latency; switching to spot is possible and cuts cost substantially, but risks the predictor pod being evicted with roughly a 2 minute interruption notice while serving live requests. Only switch to spot if the workload tolerates that risk (e.g. batch or non critical inference) and KEDA/Karpenter are tuned to reprovision fast."
  default     = "on-demand"
}

variable "enable_time_slicing" {
  type        = bool
  description = "Pass through to the gpu-operator module. When true, enables GPU time-slicing so multiple small inference replicas (e.g. several 0.5B-7B parameter model predictors) can pack onto one physical GPU instead of each requiring a full nvidia.com/gpu allocation. Optional density optimization; leave false for the simplest one-replica-per-GPU mental model."
  default     = false
}

variable "time_slicing_replicas" {
  type        = number
  description = "Number of time-sliced replicas advertised per physical GPU when enable_time_slicing is true. Only meaningful when enable_time_slicing = true."
  default     = 4
}

variable "enable_s3_model_cache" {
  type        = bool
  description = "Whether to install the Mountpoint for Amazon S3 CSI driver (modules/storage/s3-mountpoint). KServe's storageUri can pull directly from s3:// without this driver; enable it only when you want a model bucket mounted as a filesystem instead of repeatedly cold-pulling large model weights. See README for guidance."
  default     = false
}

variable "model_bucket_arn" {
  type        = string
  description = "ARN of the S3 bucket holding model weights, required only when enable_s3_model_cache = true. Scopes the S3 CSI driver's IRSA role to exactly this bucket."
  default     = ""
}

variable "grafana_admin_password" {
  type        = string
  description = "Admin password for the Grafana instance installed by the observability module. Passed through with no default so no weak default password ever ships."
  sensitive   = true
}

variable "prometheus_retention" {
  type        = string
  description = "Pass through to the observability module: how long Prometheus retains time series data on disk."
  default     = "15d"
}

variable "prometheus_storage_size" {
  type        = string
  description = "Pass through to the observability module: size of the PVC backing Prometheus's storageSpec."
  default     = "50Gi"
}

variable "tags" {
  type        = map(string)
  description = "Tags merged into every resource created by this blueprint and passed through to every composed module."
  default     = {}
}
