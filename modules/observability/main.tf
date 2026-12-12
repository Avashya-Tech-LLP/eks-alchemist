locals {
  # Kept for the module contract in CONVENTIONS.md. This module creates only Helm and
  # Kubernetes resources, which cannot carry AWS tags, so the value is not consumed.
  # tflint-ignore: terraform_unused_declarations
  module_tags = merge(var.tags, { "eks-alchemist:module" = "observability" })
  namespace   = "monitoring"

  # Kubernetes label keys cannot contain ':' (only alphanumerics, '-', '_',
  # '.', and an optional "prefix/" segment), so the module tag identifier
  # above is re-expressed with a DNS style prefix wherever it is applied as
  # an actual Kubernetes label (commonLabels/podLabels chart values, and the
  # ConfigMap labels below) instead of as a literal resource tag.
  module_labels = merge(var.tags, { "eks-alchemist.io/module" = "observability" })
}

# ---------------------------------------------------------------------------
# kube-prometheus-stack: Prometheus, Alertmanager, Grafana, kube-state-metrics
# ---------------------------------------------------------------------------

resource "helm_release" "kube_prometheus_stack" {
  name             = "${var.name}-kube-prometheus-stack"
  repository       = "https://prometheus-community.github.io/helm-charts"
  chart            = "kube-prometheus-stack"
  version          = var.kube_prometheus_stack_chart_version
  namespace        = local.namespace
  create_namespace = true

  values = [
    yamlencode({
      commonLabels = local.module_labels

      grafana = {
        adminPassword = var.grafana_admin_password
        # The sidecar watches ConfigMaps labeled grafana_dashboard = "1" in the
        # release namespace and auto-loads them, which is how this module's
        # kubernetes_config_map dashboards below get picked up.
        sidecar = {
          dashboards = {
            enabled = true
            label   = "grafana_dashboard"
          }
        }
      }

      prometheus = {
        prometheusSpec = {
          retention = var.prometheus_retention
          # PVC backed storage so retained metrics survive Prometheus pod
          # restarts instead of living only in the pod's ephemeral storage.
          storageSpec = {
            volumeClaimTemplate = {
              spec = {
                accessModes = ["ReadWriteOnce"]
                resources = {
                  requests = {
                    storage = var.prometheus_storage_size
                  }
                }
              }
            }
          }
        }
      }
    })
  ]
}

# ---------------------------------------------------------------------------
# NVIDIA DCGM Exporter: per GPU metrics (utilization, framebuffer memory, etc)
# ---------------------------------------------------------------------------

resource "helm_release" "dcgm_exporter" {
  name       = "${var.name}-dcgm-exporter"
  repository = "https://nvidia.github.io/dcgm-exporter/helm-charts"
  chart      = "dcgm-exporter"
  version    = var.dcgm_exporter_chart_version
  namespace  = local.namespace

  values = [
    yamlencode({
      podLabels = local.module_labels

      # Enabling the chart's ServiceMonitor lets kube-prometheus-stack's
      # Prometheus (which watches ServiceMonitor CRs by default) auto
      # discover and scrape the exporter without any manual scrape config.
      serviceMonitor = {
        enabled = true
      }
    })
  ]

  depends_on = [helm_release.kube_prometheus_stack]
}

# ---------------------------------------------------------------------------
# Starter Grafana dashboards, auto loaded via the Grafana sidecar above
# ---------------------------------------------------------------------------

resource "kubernetes_config_map_v1" "gpu_utilization_dashboard" {
  metadata {
    name      = "${var.name}-gpu-utilization-dashboard"
    namespace = local.namespace
    labels = merge(local.module_labels, {
      grafana_dashboard = "1"
    })
  }

  data = {
    "gpu-utilization.json" = <<-EOT
      {
        "title": "GPU Utilization",
        "uid": "eks-alchemist-gpu-utilization",
        "schemaVersion": 39,
        "version": 1,
        "editable": true,
        "timezone": "utc",
        "refresh": "30s",
        "time": {
          "from": "now-6h",
          "to": "now"
        },
        "tags": ["eks-alchemist", "gpu"],
        "panels": [
          {
            "id": 1,
            "title": "GPU Utilization (%)",
            "type": "timeseries",
            "gridPos": { "h": 8, "w": 24, "x": 0, "y": 0 },
            "fieldConfig": {
              "defaults": {
                "unit": "percent",
                "min": 0,
                "max": 100
              },
              "overrides": []
            },
            "targets": [
              {
                "expr": "DCGM_FI_DEV_GPU_UTIL",
                "legendFormat": "gpu {{gpu}} - {{Hostname}}",
                "refId": "A"
              }
            ]
          },
          {
            "id": 2,
            "title": "GPU Framebuffer Memory Used (MiB)",
            "type": "timeseries",
            "gridPos": { "h": 8, "w": 24, "x": 0, "y": 8 },
            "fieldConfig": {
              "defaults": {
                "unit": "decmbytes",
                "min": 0
              },
              "overrides": []
            },
            "targets": [
              {
                "expr": "DCGM_FI_DEV_FB_USED",
                "legendFormat": "gpu {{gpu}} - {{Hostname}}",
                "refId": "A"
              }
            ]
          }
        ]
      }
    EOT
  }

  depends_on = [helm_release.kube_prometheus_stack]
}

resource "kubernetes_config_map_v1" "node_capacity_dashboard" {
  metadata {
    name      = "${var.name}-node-capacity-dashboard"
    namespace = local.namespace
    labels = merge(local.module_labels, {
      grafana_dashboard = "1"
    })
  }

  data = {
    "node-capacity.json" = <<-EOT
      {
        "title": "Node Capacity",
        "uid": "eks-alchemist-node-capacity",
        "schemaVersion": 39,
        "version": 1,
        "editable": true,
        "timezone": "utc",
        "refresh": "30s",
        "time": {
          "from": "now-6h",
          "to": "now"
        },
        "tags": ["eks-alchemist", "capacity"],
        "panels": [
          {
            "id": 1,
            "title": "CPU: Allocatable vs Requested (cores)",
            "type": "timeseries",
            "gridPos": { "h": 8, "w": 24, "x": 0, "y": 0 },
            "fieldConfig": {
              "defaults": { "unit": "short", "min": 0 },
              "overrides": []
            },
            "targets": [
              {
                "expr": "kube_node_status_allocatable{resource=\"cpu\"}",
                "legendFormat": "allocatable - {{node}}",
                "refId": "A"
              },
              {
                "expr": "sum by (node) (kube_pod_container_resource_requests{resource=\"cpu\"})",
                "legendFormat": "requested - {{node}}",
                "refId": "B"
              }
            ]
          },
          {
            "id": 2,
            "title": "Memory: Allocatable vs Requested (bytes)",
            "type": "timeseries",
            "gridPos": { "h": 8, "w": 24, "x": 0, "y": 8 },
            "fieldConfig": {
              "defaults": { "unit": "bytes", "min": 0 },
              "overrides": []
            },
            "targets": [
              {
                "expr": "kube_node_status_allocatable{resource=\"memory\"}",
                "legendFormat": "allocatable - {{node}}",
                "refId": "A"
              },
              {
                "expr": "sum by (node) (kube_pod_container_resource_requests{resource=\"memory\"})",
                "legendFormat": "requested - {{node}}",
                "refId": "B"
              }
            ]
          },
          {
            "id": 3,
            "title": "GPU: Allocatable vs Requested (nvidia.com/gpu)",
            "type": "timeseries",
            "gridPos": { "h": 8, "w": 24, "x": 0, "y": 16 },
            "fieldConfig": {
              "defaults": { "unit": "short", "min": 0 },
              "overrides": []
            },
            "targets": [
              {
                "expr": "kube_node_status_allocatable{resource=\"nvidia_com_gpu\"}",
                "legendFormat": "allocatable - {{node}}",
                "refId": "A"
              },
              {
                "expr": "sum by (node) (kube_pod_container_resource_requests{resource=\"nvidia_com_gpu\"})",
                "legendFormat": "requested - {{node}}",
                "refId": "B"
              }
            ]
          }
        ]
      }
    EOT
  }

  depends_on = [helm_release.kube_prometheus_stack]
}
