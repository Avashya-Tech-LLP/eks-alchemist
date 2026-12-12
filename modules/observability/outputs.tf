output "kube_prometheus_stack_release_name" {
  description = "Helm release name of the kube-prometheus-stack installation (Prometheus, Alertmanager, and Grafana)."
  value       = helm_release.kube_prometheus_stack.name
}

output "dcgm_exporter_release_name" {
  description = "Helm release name of the NVIDIA DCGM Exporter installation."
  value       = helm_release.dcgm_exporter.name
}

output "namespace" {
  description = "Kubernetes namespace all observability components are installed into."
  value       = local.namespace
}
