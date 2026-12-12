variable "name" {
  type        = string
  description = "Name prefix applied to every resource created by this module, e.g. \"<name>-gpu-operator\"."
}

# Kept for the module contract in CONVENTIONS.md. This module creates only Helm and
# Kubernetes resources, which cannot carry AWS tags, so the value is not consumed.
# tflint-ignore: terraform_unused_declarations
variable "tags" {
  type        = map(string)
  description = "Tags merged into every taggable resource created by this module. Helm and Kubernetes resources have no AWS tags and do not receive these."
  default     = {}
}

variable "gpu_operator_values" {
  type        = list(string)
  description = "Raw YAML documents passed through to the gpu-operator Helm release's `values` argument. Use this to layer ClusterPolicy overrides (driver version pinning, MIG strategy, toolkit config, etc.) without adding a dedicated variable per knob."
  default     = []
}

variable "enable_time_slicing" {
  type        = bool
  description = "When true, creates a `time-slicing-config` ConfigMap and points the GPU Operator's device plugin at it, enabling GPU time-slicing (multiple pods sharing one physical GPU)."
  default     = false
}

variable "time_slicing_replicas" {
  type        = number
  description = "Number of time-sliced replicas advertised per physical GPU (nvidia.com/gpu) when enable_time_slicing is true."
  default     = 4
}

variable "enable_neuron_device_plugin" {
  type        = bool
  description = "When true, applies the AWS Neuron device plugin DaemonSet to kube-system so Trainium/Inferentia (neuron) devices on the node are advertised as allocatable resources."
  default     = false
}

variable "chart_version" {
  type        = string
  description = "Version of the NVIDIA GPU Operator Helm chart (https://helm.ngc.nvidia.com/nvidia) to install."
  default     = "v26.7.3"
}
