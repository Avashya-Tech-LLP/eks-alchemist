output "cluster_name" {
  description = "Name of the EKS cluster this blueprint creates."
  value       = module.eks_cluster.cluster_name
}

output "cluster_endpoint" {
  description = "API server endpoint for the EKS cluster."
  value       = module.eks_cluster.cluster_endpoint
}

output "vpc_id" {
  description = "ID of the VPC this blueprint creates."
  value       = module.vpc.vpc_id
}

output "gpu_nodepool_name" {
  description = "Name of the Karpenter NodePool that provisions GPU (g5 family, by default) nodes for KServe predictor pods."
  value       = "${var.name}-gpu"
}

output "gpu_ec2nodeclass_name" {
  description = "Name of the Karpenter EC2NodeClass backing the GPU NodePool."
  value       = "${var.name}-gpu"
}

output "kserve_namespace" {
  description = "Namespace KServe's controller and CRDs are installed into. InferenceServices are typically applied into an application namespace, not this one."
  value       = "kserve"
}

output "knative_namespace" {
  description = "Namespace Knative Serving's control plane runs in."
  value       = "knative-serving"
}

output "kourier_namespace" {
  description = "Namespace Kourier's gateway and controller run in."
  value       = "kourier-system"
}

output "keda_namespace" {
  description = "Namespace KEDA's operator and metrics server run in."
  value       = "keda"
}

output "observability_namespace" {
  description = "Namespace the kube-prometheus-stack and DCGM exporter are installed into, from the observability module."
  value       = module.observability.namespace
}

output "grafana_release_name" {
  description = "Helm release name of the kube-prometheus-stack installation, for building the Grafana Service name to port-forward against."
  value       = module.observability.kube_prometheus_stack_release_name
}

output "aws_load_balancer_controller_role_arn" {
  description = "ARN of the IRSA role used by the AWS Load Balancer Controller's service account."
  value       = aws_iam_role.alb_controller.arn
}

output "s3_model_cache_iam_role_arn" {
  description = "ARN of the IRSA role used by the Mountpoint for Amazon S3 CSI driver's service account, when enable_s3_model_cache is true. Null otherwise."
  value       = var.enable_s3_model_cache ? module.s3_mountpoint[0].iam_role_arn : null
}
