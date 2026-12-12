# storage/s3-mountpoint

Installs the Mountpoint for Amazon S3 CSI driver as an EKS managed add-on, with an IRSA role scoped to
read/write a single specified S3 bucket, so training jobs can mount an S3 bucket
directly as a filesystem for datasets or model artifacts.

## Inputs

| Name | Type | Description | Default |
|------|------|-------------|---------|
| `name` | `string` | Name prefix applied to every resource created by this module. | n/a |
| `cluster_name` | `string` | Name of the EKS cluster the CSI driver add-on is installed into. | n/a |
| `bucket_arn` | `string` | ARN of the S3 bucket the CSI driver is granted read/write access to. | n/a |
| `oidc_provider_arn` | `string` | IAM OIDC provider ARN for the EKS cluster (IRSA). | n/a |
| `oidc_provider_url` | `string` | IAM OIDC provider issuer URL without the `https://` prefix (IRSA). | n/a |
| `tags` | `map(string)` | Tags merged into every taggable resource created by this module. | `{}` |

## Outputs

| Name | Description |
|------|-------------|
| `csi_driver_addon_arn` | ARN of the aws-mountpoint-s3-csi-driver EKS managed add-on. |
| `iam_role_arn` | ARN of the IRSA role used by the CSI driver's service account. |

## Usage

```hcl
module "s3_mountpoint" {
  source = "../../modules/storage/s3-mountpoint"

  name         = "training-cluster"
  cluster_name = module.eks_cluster.cluster_name
  bucket_arn = aws_s3_bucket.training_data.arn

  oidc_provider_arn = module.eks_cluster.oidc_provider_arn
  oidc_provider_url = module.eks_cluster.oidc_provider_url

  tags = {
    Environment = "dev"
  }
}
```
