locals {
  namespace                   = "gpu-operator"
  time_slicing_configmap_name = "time-slicing-config"
}

resource "helm_release" "gpu_operator" {
  name             = "${var.name}-gpu-operator"
  repository       = "https://helm.ngc.nvidia.com/nvidia"
  chart            = "gpu-operator"
  version          = var.chart_version
  namespace        = local.namespace
  create_namespace = true

  values = var.gpu_operator_values

  set = var.enable_time_slicing ? [
    {
      name  = "devicePlugin.config.name"
      value = local.time_slicing_configmap_name
    },
    {
      name  = "devicePlugin.config.default"
      value = "default"
    },
  ] : []
}

# Standard NVIDIA GPU Operator time-slicing ConfigMap: a "default" key holding a
# sharing.timeSlicing.resources block for nvidia.com/gpu. Referenced by the Helm
# values above via devicePlugin.config.name / devicePlugin.config.default.
resource "kubernetes_config_map_v1" "time_slicing" {
  count = var.enable_time_slicing ? 1 : 0

  metadata {
    name      = local.time_slicing_configmap_name
    namespace = local.namespace
  }

  data = {
    default = yamlencode({
      version = "v1"
      flags = {
        migStrategy = "none"
      }
      sharing = {
        timeSlicing = {
          resources = [
            {
              name     = "nvidia.com/gpu"
              replicas = var.time_slicing_replicas
            }
          ]
        }
      }
    })
  }

  # The namespace is created by the Helm release above (create_namespace = true),
  # so the ConfigMap must wait for it to exist before it can be applied into it.
  depends_on = [helm_release.gpu_operator]
}

# AWS Neuron device plugin for Trainium/Inferentia. No official Helm chart exists
# for this component, so the upstream DaemonSet manifest is applied directly.
resource "kubernetes_manifest" "neuron_device_plugin" {
  count = var.enable_neuron_device_plugin ? 1 : 0

  manifest = yamldecode(<<-YAML
    apiVersion: apps/v1
    kind: DaemonSet
    metadata:
      name: ${var.name}-neuron-device-plugin
      namespace: kube-system
      labels:
        app.kubernetes.io/name: neuron-device-plugin
        app.kubernetes.io/managed-by: terraform
    spec:
      selector:
        matchLabels:
          name: neuron-device-plugin-ds
      updateStrategy:
        type: RollingUpdate
      template:
        metadata:
          labels:
            name: neuron-device-plugin-ds
        spec:
          tolerations:
            - key: aws.amazon.com/neuron
              operator: Exists
              effect: NoSchedule
          priorityClassName: system-node-critical
          affinity:
            nodeAffinity:
              requiredDuringSchedulingIgnoredDuringExecution:
                nodeSelectorTerms:
                  - matchExpressions:
                      - key: kubernetes.io/arch
                        operator: In
                        values:
                          - amd64
          containers:
            - name: neuron-device-plugin
              image: public.ecr.aws/neuron/neuron-device-plugin:2.19.16.0
              imagePullPolicy: Always
              env:
                - name: KUBECONFIG
                  value: /etc/kubernetes/kubelet.conf
              securityContext:
                allowPrivilegeEscalation: false
                capabilities:
                  drop:
                    - ALL
              volumeMounts:
                - name: device-plugin
                  mountPath: /var/lib/kubelet/device-plugins
          volumes:
            - name: device-plugin
              hostPath:
                path: /var/lib/kubelet/device-plugins
  YAML
  )
}
