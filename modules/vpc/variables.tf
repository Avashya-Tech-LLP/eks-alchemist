variable "name" {
  type        = string
  description = "Name prefix applied to every resource created by this module, e.g. \"$${var.name}-vpc\"."
}

variable "vpc_cidr" {
  type        = string
  description = "IPv4 CIDR block for the VPC. Public and private subnets are carved out of this block, one /24 each per AZ."
  default     = "10.0.0.0/16"
}

variable "azs" {
  type        = list(string)
  description = "Availability zones to spread the VPC's public and private subnets across. Callers control this explicitly since GPU capacity availability varies by AZ."
}

variable "single_nat_gateway" {
  type        = bool
  description = "Use a single shared NAT gateway for all private subnets instead of one NAT gateway per AZ. Set to true for cost conscious dev environments; leave false (one NAT per AZ) for production resilience."
  default     = false
}

variable "tags" {
  type        = map(string)
  description = "Tags merged into every resource created by this module."
  default     = {}
}
