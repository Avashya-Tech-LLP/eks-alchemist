output "gpu_operator_release_name" {
  description = "Name of the gpu-operator Helm release."
  value       = helm_release.gpu_operator.name
}

output "namespace" {
  description = "Kubernetes namespace the GPU Operator (and, if enabled, its time-slicing ConfigMap) is installed into."
  value       = local.namespace
}
