variable "name" {
  type        = string
  description = "Name prefix applied to every resource created by this module, e.g. \"<name>-fsx-lustre\"."
}

variable "cluster_name" {
  type        = string
  description = "Name of the EKS cluster the CSI driver add-on is installed into."
}

variable "vpc_id" {
  type        = string
  description = "ID of the VPC the FSx for Lustre file system's security group is created in."
}

variable "subnet_id" {
  type        = string
  description = "A single private subnet ID to launch the file system in. FSx for Lustre file systems are single-AZ (each PERSISTENT_2/SCRATCH_2 file system lives in exactly one subnet/AZ), so this module takes one subnet ID rather than the module-wide `private_subnet_ids` list. Pick the AZ your GPU/Trainium node pools primarily schedule into to minimize cross-AZ data transfer."
}

variable "vpc_cidr_block" {
  type        = string
  description = "IPv4 CIDR block of the VPC, used to scope the Lustre security group's ingress rules to in-VPC traffic only."
}

variable "oidc_provider_arn" {
  type        = string
  description = "IAM OIDC provider ARN for the EKS cluster, used to build the FSx CSI driver controller's IRSA trust policy."
}

variable "oidc_provider_url" {
  type        = string
  description = "IAM OIDC provider issuer URL (without the https:// prefix), used to build the FSx CSI driver controller's IRSA trust policy."
}

variable "storage_capacity" {
  type        = number
  description = "Storage capacity of the file system, in GiB. Must be 1200 or a multiple of 2400 for SCRATCH_2/PERSISTENT_2 deployment types."
  default     = 1200
}

variable "deployment_type" {
  type        = string
  description = "FSx for Lustre deployment type. One of SCRATCH_1, SCRATCH_2, PERSISTENT_1, PERSISTENT_2."
  default     = "PERSISTENT_2"
}

variable "per_unit_storage_throughput" {
  type        = number
  description = "Per-unit storage throughput in MB/s/TiB. Only applies to PERSISTENT_1/PERSISTENT_2 deployment types; ignored otherwise."
  default     = 125
}

variable "s3_import_path" {
  type        = string
  description = "S3 URI (e.g. s3://my-bucket/training-data) to lazily import training data from via a data repository association. Set to \"\" (the default) to disable S3 import."
  default     = ""
}

variable "s3_export_path" {
  type        = string
  description = "S3 URI (e.g. s3://my-bucket/checkpoints) to export file system changes (e.g. checkpoints) to via a data repository association. Set to \"\" (the default) to disable S3 export."
  default     = ""
}

variable "tags" {
  type        = map(string)
  description = "Tags merged into every taggable resource created by this module. Helm resources have no AWS tags and do not receive these."
  default     = {}
}
