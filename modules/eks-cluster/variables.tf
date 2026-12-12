variable "name" {
  type        = string
  description = "Name prefix used for the EKS cluster and every resource this module creates, e.g. \"team-eks\"."
}

variable "kubernetes_version" {
  type        = string
  description = "Kubernetes version for the EKS control plane."
  default     = "1.36"
}

variable "vpc_id" {
  type        = string
  description = "VPC ID (from the vpc module's `vpc_id` output) in which the cluster and its node groups are created."
}

variable "private_subnet_ids" {
  type        = list(string)
  description = "Private subnet IDs (from the vpc module's `private_subnet_ids` output) used for the EKS control plane cross account ENIs and for worker nodes."
}

variable "public_access" {
  type        = bool
  description = "Whether the EKS API server endpoint is reachable from the public internet."
  default     = true
}

variable "private_access" {
  type        = bool
  description = "Whether the EKS API server endpoint is reachable from within the VPC."
  default     = true
}

variable "system_node_instance_types" {
  type        = list(string)
  description = "Instance types for the default system managed node group that runs CoreDNS, kube-proxy, the VPC CNI, and controller pods such as Karpenter's own controller. Not intended for GPU workloads."
  default     = ["m6i.large"]
}

variable "tags" {
  type        = map(string)
  description = "Tags merged into every resource created by this module."
  default     = {}
}
