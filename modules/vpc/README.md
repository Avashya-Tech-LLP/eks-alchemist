# vpc

Builds a 3 AZ VPC with public and private subnets, an internet gateway, NAT gateway(s), and the VPC endpoints (S3 gateway, plus ECR API, ECR DKR, and STS interface endpoints in the private subnets) that GPU/ML EKS workloads need to reliably pull container images and assume IAM roles even when NAT capacity is degraded. Private and public subnets are tagged for Kubernetes and Karpenter subnet discovery so downstream modules (`eks-cluster`, `karpenter`) can find them without any extra wiring.

## Inputs

| Name | Type | Description | Default |
|------|------|-------------|---------|
| `name` | `string` | Name prefix applied to every resource created by this module, e.g. `"${var.name}-vpc"`. | n/a |
| `vpc_cidr` | `string` | IPv4 CIDR block for the VPC. Public and private subnets are carved out of this block, one /24 each per AZ. | `"10.0.0.0/16"` |
| `azs` | `list(string)` | Availability zones to spread the VPC's public and private subnets across. Callers control this explicitly since GPU capacity availability varies by AZ. | n/a |
| `single_nat_gateway` | `bool` | Use a single shared NAT gateway for all private subnets instead of one NAT gateway per AZ. Set to `true` for cost conscious dev environments; leave `false` (one NAT per AZ) for production resilience. | `false` |
| `tags` | `map(string)` | Tags merged into every resource created by this module. | `{}` |

## Outputs

| Name | Description |
|------|-------------|
| `vpc_id` | ID of the VPC. |
| `private_subnet_ids` | IDs of the private subnets, one per AZ. |
| `public_subnet_ids` | IDs of the public subnets, one per AZ. |
| `vpc_cidr_block` | IPv4 CIDR block of the VPC. |

## Usage

```hcl
module "vpc" {
  source = "../../modules/vpc"

  name = "ml-training"
  azs  = ["us-east-1a", "us-east-1b", "us-east-1c"]

  # single_nat_gateway = true  # uncomment for a cheaper dev environment

  tags = {
    Environment = "dev"
  }
}
```
