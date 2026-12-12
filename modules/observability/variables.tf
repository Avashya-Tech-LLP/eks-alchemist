variable "name" {
  type        = string
  description = "Name prefix applied to every resource created by this module, e.g. \"$${var.name}-kube-prometheus-stack\"."
}

variable "grafana_admin_password" {
  type        = string
  description = "Admin password for the Grafana instance installed by the kube-prometheus-stack chart. Required with no default so no weak default password ever ships."
  sensitive   = true
}

variable "prometheus_retention" {
  type        = string
  description = "How long Prometheus retains time series data on disk, e.g. \"15d\"."
  default     = "15d"
}

variable "prometheus_storage_size" {
  type        = string
  description = "Size of the PersistentVolumeClaim backing Prometheus's storageSpec, e.g. \"50Gi\". Backed by a PVC (not ephemeral storage) so retained data survives pod restarts."
  default     = "50Gi"
}

variable "dcgm_exporter_chart_version" {
  type        = string
  description = "Version of the NVIDIA dcgm-exporter Helm chart to install."
  default     = "4.10.0"
}

variable "kube_prometheus_stack_chart_version" {
  type        = string
  description = "Version of the prometheus-community/kube-prometheus-stack Helm chart to install."
  default     = "96.2.1"
}

variable "tags" {
  type        = map(string)
  description = "Tags merged into every resource created by this module. Applied as commonLabels/podLabels on Helm managed resources and as labels on the ConfigMaps this module creates directly, since Helm/Kubernetes resources cannot receive AWS style tags."
  default     = {}
}
