# observability

Installs the cluster observability stack for eks-alchemist: the
`kube-prometheus-stack` chart (Prometheus, Alertmanager, Grafana, and
kube-state-metrics) into the `monitoring` namespace with PVC backed Prometheus
storage, the NVIDIA DCGM Exporter with a `ServiceMonitor` so Prometheus auto
discovers per GPU metrics, and two starter Grafana dashboards ("GPU
Utilization" and "Node Capacity") provisioned as labeled ConfigMaps that
Grafana's sidecar auto loads.

## Inputs

| Name | Type | Description | Default |
|---|---|---|---|
| `name` | `string` | Name prefix applied to every resource created by this module. | n/a |
| `grafana_admin_password` | `string` | Admin password for the Grafana instance. Sensitive, required, no default. | n/a |
| `prometheus_retention` | `string` | How long Prometheus retains time series data on disk. | `"15d"` |
| `prometheus_storage_size` | `string` | Size of the PVC backing Prometheus's storageSpec. | `"50Gi"` |
| `dcgm_exporter_chart_version` | `string` | Version of the NVIDIA dcgm-exporter Helm chart. | `"4.10.0"` |
| `kube_prometheus_stack_chart_version` | `string` | Version of the prometheus-community/kube-prometheus-stack Helm chart. | `"96.2.1"` |
| `tags` | `map(string)` | Tags merged into every resource created by this module. | `{}` |

## Outputs

| Name | Description |
|---|---|
| `kube_prometheus_stack_release_name` | Helm release name of the kube-prometheus-stack installation. |
| `dcgm_exporter_release_name` | Helm release name of the NVIDIA DCGM Exporter installation. |
| `namespace` | Kubernetes namespace all observability components are installed into. |

## Usage

```hcl
module "observability" {
  source = "../../modules/observability"

  name                    = "eks-alchemist-dev"
  grafana_admin_password  = var.grafana_admin_password
  prometheus_retention    = "15d"
  prometheus_storage_size = "50Gi"

  tags = {
    Environment = "dev"
  }
}
```

Reach Grafana for v1 via `kubectl port-forward -n monitoring svc/<name>-kube-prometheus-stack-grafana 3000:80` (log in as `admin` with `grafana_admin_password`); exposing it through an ingress/ALB is left to whichever blueprint composes this module.
