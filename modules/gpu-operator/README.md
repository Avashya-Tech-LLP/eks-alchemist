# gpu-operator

Installs the NVIDIA GPU Operator via Helm so that GPU nodes (driver, container toolkit,
device plugin, DCGM exporter, etc.) are fully managed by Kubernetes. Optionally enables
GPU time-slicing (multiple pods sharing one physical GPU) and the AWS Neuron device
plugin for Trainium/Inferentia instances.

## Inputs

| Name | Type | Description | Default |
|------|------|-------------|---------|
| `name` | `string` | Name prefix applied to every resource created by this module. | n/a |
| `chart_version` | `string` | Version of the NVIDIA GPU Operator Helm chart to install. | `"v26.7.3"` |
| `tags` | `map(string)` | Tags merged into every taggable resource created by this module. Helm/Kubernetes resources have no AWS tags. | `{}` |
| `gpu_operator_values` | `list(string)` | Raw YAML documents passed through to the gpu-operator Helm release's `values` argument, for ClusterPolicy overrides. | `[]` |
| `enable_time_slicing` | `bool` | Enable GPU time-slicing via a `time-slicing-config` ConfigMap. | `false` |
| `time_slicing_replicas` | `number` | Time-sliced replicas advertised per physical GPU when time-slicing is enabled. | `4` |
| `enable_neuron_device_plugin` | `bool` | Apply the AWS Neuron device plugin DaemonSet (Trainium/Inferentia) into `kube-system`. | `false` |

## Outputs

| Name | Description |
|------|-------------|
| `gpu_operator_release_name` | Name of the gpu-operator Helm release. |
| `namespace` | Namespace the GPU Operator is installed into. |

## Usage

```hcl
module "gpu_operator" {
  source = "../../modules/gpu-operator"

  name = "training-cluster"

  enable_time_slicing    = true
  time_slicing_replicas  = 4

  gpu_operator_values = [
    yamlencode({
      driver = {
        enabled = true
      }
    })
  ]

  tags = {
    Environment = "dev"
  }
}
```

## Notes

* This module never declares `provider "helm" {}` or `provider "kubernetes" {}` blocks. The
  caller (blueprint) must configure both providers against the target EKS cluster.
* `enable_neuron_device_plugin` applies a raw DaemonSet manifest via `kubernetes_manifest`
  rather than a Helm chart, since AWS does not publish an official Neuron device plugin chart.
