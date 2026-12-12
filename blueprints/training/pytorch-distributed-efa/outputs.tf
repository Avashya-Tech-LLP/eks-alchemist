output "cluster_name" {
  description = "Name of the EKS cluster."
  value       = module.eks_cluster.cluster_name
}

output "cluster_endpoint" {
  description = "API server endpoint for the EKS cluster."
  value       = module.eks_cluster.cluster_endpoint
}

output "vpc_id" {
  description = "ID of the VPC."
  value       = module.vpc.vpc_id
}

output "training_subnet_id" {
  description = "Single private subnet ID all EFA training nodes and the FSx for Lustre file system are co located in."
  value       = local.training_subnet_id
}

output "efa_security_group_id" {
  description = "ID of the security group attached to EFA training node interfaces, including the self referencing allow-all rule EFA requires between members."
  value       = aws_security_group.efa.id
}

output "placement_group_name" {
  description = "Name of the cluster placement group EFA training nodes launch into."
  value       = aws_placement_group.training.name
}

output "training_node_group_name" {
  description = "Name of the EFA enabled managed node group used for distributed training."
  value       = aws_eks_node_group.efa.node_group_name
}

output "training_node_iam_role_arn" {
  description = "ARN of the IAM role assumed by EFA training node instances."
  value       = aws_iam_role.training_node.arn
}

output "fsx_file_system_id" {
  description = "ID of the FSx for Lustre file system, used as the volumeHandle in examples/fsx-storageclass-and-pvc.yaml."
  value       = module.fsx_lustre.file_system_id
}

output "fsx_file_system_dns_name" {
  description = "DNS name used to mount the FSx for Lustre file system."
  value       = module.fsx_lustre.file_system_dns_name
}

output "fsx_mount_name" {
  description = "Mount name required as part of the Lustre client mount command and the PV's volumeAttributes.mountname."
  value       = module.fsx_lustre.mount_name
}

output "observability_namespace" {
  description = "Kubernetes namespace the observability stack (Prometheus, Grafana, DCGM exporter) is installed into."
  value       = module.observability.namespace
}

output "trainer_release_name" {
  description = "Name of the Kubeflow Trainer v2 Helm release."
  value       = helm_release.kubeflow_trainer.name
}

output "mpi_operator_manifest_count" {
  description = "Number of Kubernetes manifest documents applied from the pinned Kubeflow MPI Operator release."
  value       = length(local.mpi_operator_docs)
}
