variable "name" {
  type        = string
  description = "Name prefix applied to every resource created by this module, e.g. \"$${var.name}-karpenter\"."
}

variable "cluster_name" {
  type        = string
  description = "Name of the EKS cluster Karpenter provisions nodes into. Used to scope IAM permissions to resources tagged for this cluster and passed to the Karpenter chart as settings.clusterName."
}

variable "cluster_endpoint" {
  type        = string
  description = "EKS cluster API server endpoint. Passed to the Karpenter chart as settings.clusterEndpoint so the controller can reach the API server."
}

variable "oidc_provider_arn" {
  type        = string
  description = "ARN of the IAM OIDC provider for the EKS cluster, used to build the IRSA trust policy for the Karpenter controller role."
}

variable "oidc_provider_url" {
  type        = string
  description = "Issuer URL of the EKS cluster's OIDC provider, without the \"https://\" prefix, as required by IRSA trust policy conditions."
}

variable "karpenter_chart_version" {
  type        = string
  description = "Version of the Karpenter Helm chart (oci://public.ecr.aws/karpenter/karpenter) to install. Pin to a recent stable release."
  default     = "1.15.4"
}

variable "tags" {
  type        = map(string)
  description = "Tags merged into every resource created by this module."
  default     = {}
}
