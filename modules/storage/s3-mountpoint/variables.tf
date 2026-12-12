variable "name" {
  type        = string
  description = "Name prefix applied to every resource created by this module, e.g. \"<name>-s3-csi-driver\"."
}

variable "cluster_name" {
  type        = string
  description = "Name of the EKS cluster the CSI driver add-on is installed into."
}

variable "bucket_arn" {
  type        = string
  description = "ARN of the S3 bucket the Mountpoint for Amazon S3 CSI driver is granted read/write access to. The driver's IAM policy is scoped to this bucket and its objects (bucket_arn/*) only."
}

variable "oidc_provider_arn" {
  type        = string
  description = "IAM OIDC provider ARN for the EKS cluster, used to build the S3 CSI driver controller's IRSA trust policy."
}

variable "oidc_provider_url" {
  type        = string
  description = "IAM OIDC provider issuer URL (without the https:// prefix), used to build the S3 CSI driver controller's IRSA trust policy."
}

variable "tags" {
  type        = map(string)
  description = "Tags merged into every taggable resource created by this module. Helm resources have no AWS tags and do not receive these."
  default     = {}
}
