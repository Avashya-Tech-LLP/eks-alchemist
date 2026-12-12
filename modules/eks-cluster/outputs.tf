output "cluster_name" {
  description = "Name of the EKS cluster."
  value       = aws_eks_cluster.this.name
}

output "cluster_endpoint" {
  description = "API server endpoint for the EKS cluster."
  value       = aws_eks_cluster.this.endpoint
}

output "cluster_certificate_authority_data" {
  description = "Base64 encoded certificate authority data for the EKS cluster's API server, used to authenticate to it."
  value       = aws_eks_cluster.this.certificate_authority[0].data
}

output "oidc_provider_arn" {
  description = "ARN of the IAM OIDC identity provider for the cluster. Used by other modules (karpenter, gpu-operator, storage) to build IRSA trust policies."
  value       = aws_iam_openid_connect_provider.this.arn
}

output "oidc_provider_url" {
  description = "Issuer URL of the cluster's OIDC provider, without the https:// prefix, as required by IRSA trust policy conditions."
  value       = local.oidc_provider_url
}

output "cluster_security_group_id" {
  description = "ID of the security group that EKS automatically creates and manages for the cluster control plane."
  value       = aws_eks_cluster.this.vpc_config[0].cluster_security_group_id
}

output "node_security_group_id" {
  description = "ID of the security group attached to the default system managed node group's worker nodes."
  value       = aws_security_group.node.id
}
