# karpenter

Installs the Karpenter (karpenter.sh) node autoscaler controller onto an existing EKS cluster: the IAM role the controller pod assumes via IRSA, the IAM role and instance profile that the EC2 instances Karpenter launches will assume, the SQS queue and EventBridge rules that wire up spot interruption and rebalance handling, and the `helm_release` for the Karpenter controller chart itself. It does not create any `NodePool` or `EC2NodeClass` resources; those are defined per blueprint, since GPU family, EFA enablement, and spot/on demand mix differ between training and inference blueprints.

## Inputs

| Name | Type | Description | Default |
| --- | --- | --- | --- |
| `name` | `string` | Name prefix applied to every resource created by this module. | n/a |
| `cluster_name` | `string` | Name of the EKS cluster Karpenter provisions nodes into. | n/a |
| `cluster_endpoint` | `string` | EKS cluster API server endpoint. | n/a |
| `oidc_provider_arn` | `string` | ARN of the IAM OIDC provider for the EKS cluster. | n/a |
| `oidc_provider_url` | `string` | Issuer URL of the EKS cluster's OIDC provider, without the `https://` prefix. | n/a |
| `karpenter_chart_version` | `string` | Version of the Karpenter Helm chart to install. | `"1.15.4"` |
| `tags` | `map(string)` | Tags merged into every resource created by this module. | `{}` |

## Outputs

| Name | Description |
| --- | --- |
| `node_iam_role_name` | Name of the IAM role assumed by EC2 instances that Karpenter launches. |
| `node_iam_role_arn` | ARN of the IAM role assumed by EC2 instances that Karpenter launches. |
| `instance_profile_name` | Name of the IAM instance profile built from the node IAM role. |
| `queue_name` | Name of the SQS interruption handling queue. |
| `karpenter_release_name` | Name of the `helm_release` for the Karpenter controller chart. |

## Usage

This module inherits its `aws`, `helm`, and `kubernetes` provider configuration from the caller; it declares no provider blocks of its own. A blueprint composes it with the `eks-cluster` module's outputs, and configures the real providers itself per the conventions doc:

```hcl
provider "aws" {
  region = var.region
}

data "aws_eks_cluster_auth" "this" {
  name = module.eks_cluster.cluster_name
}

provider "kubernetes" {
  host                   = module.eks_cluster.cluster_endpoint
  cluster_ca_certificate = base64decode(module.eks_cluster.cluster_certificate_authority_data)
  token                  = data.aws_eks_cluster_auth.this.token
}

provider "helm" {
  kubernetes {
    host                   = module.eks_cluster.cluster_endpoint
    cluster_ca_certificate = base64decode(module.eks_cluster.cluster_certificate_authority_data)
    token                  = data.aws_eks_cluster_auth.this.token
  }
}

module "karpenter" {
  source = "../../modules/karpenter"

  name              = "training-cluster"
  cluster_name      = module.eks_cluster.cluster_name
  cluster_endpoint  = module.eks_cluster.cluster_endpoint
  oidc_provider_arn = module.eks_cluster.oidc_provider_arn
  oidc_provider_url = module.eks_cluster.oidc_provider_url

  tags = {
    Environment = "prod"
  }
}
```

## NodePool and EC2NodeClass

This module stops at the controller. `NodePool` and `EC2NodeClass` are Karpenter custom resources applied at the blueprint level (as `kubectl_manifest` resources, per the conventions doc), because GPU instance family, EFA enablement, and the spot/on demand capacity mix are blueprint specific decisions, not something a shared controller module should hard code. A blueprint's `main.tf` references this module's `node_iam_role_name` output when building its `EC2NodeClass`, for example (illustration only, not a resource defined by this module):

```hcl
resource "kubectl_manifest" "gpu_ec2nodeclass" {
  yaml_body = yamlencode({
    apiVersion = "karpenter.k8s.aws/v1"
    kind       = "EC2NodeClass"
    metadata   = { name = "gpu-training" }
    spec       = { role = module.karpenter.node_iam_role_name, amiFamily = "AL2023", subnetSelectorTerms = [{ tags = { "karpenter.sh/discovery" = module.eks_cluster.cluster_name } }] }
  })
}
```
