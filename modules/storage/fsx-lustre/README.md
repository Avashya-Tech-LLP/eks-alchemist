# storage/fsx-lustre

Provisions an Amazon FSx for Lustre file system for high-throughput training data and
checkpoint storage, along with the IRSA role and the `aws-fsx-csi-driver` EKS managed add-on
so pods can mount it via a Kubernetes `PersistentVolumeClaim`.

## Inputs

| Name | Type | Description | Default |
|------|------|-------------|---------|
| `name` | `string` | Name prefix applied to every resource created by this module. | n/a |
| `cluster_name` | `string` | Name of the EKS cluster the CSI driver add-on is installed into. | n/a |
| `vpc_id` | `string` | VPC ID the file system's security group is created in. | n/a |
| `subnet_id` | `string` | A single private subnet ID to launch the file system in (see note below). | n/a |
| `vpc_cidr_block` | `string` | VPC CIDR block, used to scope the Lustre security group's ingress rules. | n/a |
| `oidc_provider_arn` | `string` | IAM OIDC provider ARN for the EKS cluster (IRSA). | n/a |
| `oidc_provider_url` | `string` | IAM OIDC provider issuer URL without the `https://` prefix (IRSA). | n/a |
| `storage_capacity` | `number` | Storage capacity in GiB. | `1200` |
| `deployment_type` | `string` | One of `SCRATCH_1`, `SCRATCH_2`, `PERSISTENT_1`, `PERSISTENT_2`. | `"PERSISTENT_2"` |
| `per_unit_storage_throughput` | `number` | Per-unit storage throughput (MB/s/TiB); only applies to PERSISTENT types. | `125` |
| `s3_import_path` | `string` | S3 URI to lazily import training data from. `""` disables import. | `""` |
| `s3_export_path` | `string` | S3 URI to export file system changes (e.g. checkpoints) to. `""` disables export. | `""` |
| `tags` | `map(string)` | Tags merged into every taggable resource created by this module. | `{}` |

## Outputs

| Name | Description |
|------|-------------|
| `file_system_id` | ID of the FSx for Lustre file system. |
| `file_system_dns_name` | DNS name used to mount the file system. |
| `mount_name` | Mount name required as part of the Lustre client mount command. |
| `csi_driver_addon_arn` | ARN of the aws-fsx-csi-driver EKS managed add-on. |

## Why `subnet_id` is a single string, not a list

FSx for Lustre file systems are single-AZ: `PERSISTENT_2` and `SCRATCH_2` deployment
types (and, in practice, `PERSISTENT_1`/`SCRATCH_1` too) are created in exactly one
subnet and cannot span multiple AZs the way an EKS cluster's node groups do. The rest
of this repo's modules take a module-wide `private_subnet_ids` list (see
`CONVENTIONS.md`), but that contract does not fit a resource that is only ever backed
by one subnet, so this module takes a single `subnet_id` instead. Callers typically
pass `module.vpc.private_subnet_ids[0]`, or whichever AZ their GPU/Trainium capacity
is concentrated in, to minimize cross-AZ latency between compute and storage.

## Usage

```hcl
module "fsx_lustre" {
  source = "../../modules/storage/fsx-lustre"

  name           = "training-cluster"
  cluster_name   = module.eks_cluster.cluster_name
  vpc_id         = module.vpc.vpc_id
  subnet_id      = module.vpc.private_subnet_ids[0]
  vpc_cidr_block = module.vpc.vpc_cidr_block

  oidc_provider_arn = module.eks_cluster.oidc_provider_arn
  oidc_provider_url = module.eks_cluster.oidc_provider_url

  storage_capacity = 2400
  deployment_type  = "PERSISTENT_2"

  s3_import_path = "s3://my-training-data-bucket/datasets"
  s3_export_path = "s3://my-training-data-bucket/checkpoints"

  tags = {
    Environment = "dev"
  }
}
```
