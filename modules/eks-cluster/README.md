# eks-cluster

Provisions an EKS cluster control plane with KMS backed secrets encryption, an IAM OIDC identity provider for IRSA, a small on demand managed node group for system and critical addon pods (CoreDNS, kube-proxy, VPC CNI, Karpenter's own controller), and the core EKS managed addons (vpc-cni, coredns, kube-proxy, aws-ebs-csi-driver). This module intentionally does not run GPU workloads; GPU capacity is provisioned separately (e.g. by the `karpenter` module plus blueprint level `NodePool`/`EC2NodeClass` manifests).

## Inputs

| Name | Type | Description | Default |
|------|------|-------------|---------|
| `name` | `string` | Name prefix used for the EKS cluster and every resource this module creates. | n/a |
| `kubernetes_version` | `string` | Kubernetes version for the EKS control plane. | `"1.36"` |
| `vpc_id` | `string` | VPC ID (from the `vpc` module's `vpc_id` output). | n/a |
| `private_subnet_ids` | `list(string)` | Private subnet IDs (from the `vpc` module's `private_subnet_ids` output) used for the control plane ENIs and worker nodes. | n/a |
| `public_access` | `bool` | Whether the EKS API server endpoint is reachable from the public internet. | `true` |
| `private_access` | `bool` | Whether the EKS API server endpoint is reachable from within the VPC. | `true` |
| `system_node_instance_types` | `list(string)` | Instance types for the default system managed node group. | `["m6i.large"]` |
| `tags` | `map(string)` | Tags merged into every resource created by this module. | `{}` |

## Outputs

| Name | Description |
|------|-------------|
| `cluster_name` | Name of the EKS cluster. |
| `cluster_endpoint` | API server endpoint for the EKS cluster. |
| `cluster_certificate_authority_data` | Base64 encoded certificate authority data for the cluster's API server. |
| `oidc_provider_arn` | ARN of the IAM OIDC identity provider for the cluster, for building IRSA trust policies. |
| `oidc_provider_url` | Issuer URL of the cluster's OIDC provider, without the `https://` prefix. |
| `cluster_security_group_id` | ID of the security group EKS creates and manages for the cluster control plane. |
| `node_security_group_id` | ID of the security group attached to the default system node group's worker nodes. |

## Usage

```hcl
module "vpc" {
  source = "../../modules/vpc"

  name = "team-eks"
  tags = { team = "ml-platform" }
}

module "eks_cluster" {
  source = "../../modules/eks-cluster"

  name                = "team-eks"
  kubernetes_version  = "1.36"
  vpc_id              = module.vpc.vpc_id
  private_subnet_ids  = module.vpc.private_subnet_ids

  public_access  = true
  private_access = true

  system_node_instance_types = ["m6i.large"]

  tags = { team = "ml-platform" }
}
```

Other modules that need cluster context (e.g. `karpenter`, `gpu-operator`, `storage`) consume `module.eks_cluster.cluster_name`, `module.eks_cluster.oidc_provider_arn`, and `module.eks_cluster.oidc_provider_url` to build their own IRSA trust policies, per the IRSA pattern in `CONVENTIONS.md`.
