locals {
  module_tags = merge(var.tags, { "eks-alchemist:module" = "blueprints/inference/kserve-vllm" })

  # Pinned chart/release versions for the components this blueprint installs
  # directly (as opposed to the foundation modules, which pin their own chart
  # versions internally). Bump these deliberately, not silently on every apply.
  knative_serving_version      = "knative-v1.24.2"
  net_kourier_version          = "knative-v1.24.2"
  kserve_chart_version         = "v0.21.0"
  keda_chart_version           = "2.21.1"
  alb_controller_chart_version = "3.7.1"

  alb_controller_namespace       = "kube-system"
  alb_controller_service_account = "aws-load-balancer-controller"
}

# =============================================================================
# Foundation: VPC, EKS control plane, Karpenter controller
# =============================================================================

module "vpc" {
  source = "../../../modules/vpc"

  name               = var.name
  vpc_cidr           = var.vpc_cidr
  azs                = var.azs
  single_nat_gateway = var.single_nat_gateway

  tags = var.tags
}

module "eks_cluster" {
  source = "../../../modules/eks-cluster"

  name               = var.name
  kubernetes_version = var.kubernetes_version
  vpc_id             = module.vpc.vpc_id
  private_subnet_ids = module.vpc.private_subnet_ids

  system_node_instance_types = var.system_node_instance_types

  tags = var.tags
}

module "karpenter" {
  source = "../../../modules/karpenter"

  name              = var.name
  cluster_name      = module.eks_cluster.cluster_name
  cluster_endpoint  = module.eks_cluster.cluster_endpoint
  oidc_provider_arn = module.eks_cluster.oidc_provider_arn
  oidc_provider_url = module.eks_cluster.oidc_provider_url

  tags = var.tags
}

# =============================================================================
# GPU EC2NodeClass and NodePool
#
# Not part of the karpenter module (per CONVENTIONS.md and the karpenter
# module's README): GPU instance family, capacity type, and taints are
# blueprint specific decisions. amiFamily = "AL2023" is Karpenter's standard
# non GPU specific AMI family selector; Karpenter's own SSM based AMI
# resolution automatically swaps in the NVIDIA accelerated variant of the
# AL2023 EKS optimized AMI once it sees the NodePool's instance-family
# requirement resolves to accelerated instance types (g5 here), so no
# separate "GPU" amiFamily value exists or is needed. That accelerated AMI
# already ships a baked in NVIDIA driver; the gpu-operator module installed
# below also manages a containerized driver by default. Modern GPU Operator
# releases detect a pre-installed driver and skip installing their own, but
# if you see driver conflicts in `kubectl logs` on the nvidia-driver-daemonset
# pods, pass `driver = { enabled = false }` via the gpu-operator module's
# gpu_operator_values variable to make the AMI's baked in driver authoritative.
# =============================================================================

resource "kubectl_manifest" "gpu_ec2nodeclass" {
  yaml_body = yamlencode({
    apiVersion = "karpenter.k8s.aws/v1"
    kind       = "EC2NodeClass"
    metadata = {
      name = "${var.name}-gpu"
    }
    spec = {
      role      = module.karpenter.node_iam_role_name
      amiFamily = "AL2023"

      subnetSelectorTerms = [
        {
          tags = {
            "karpenter.sh/discovery" = var.name
          }
        }
      ]

      securityGroupSelectorTerms = [
        {
          id = module.eks_cluster.node_security_group_id
        }
      ]

      tags = local.module_tags
    }
  })

  depends_on = [module.karpenter]
}

resource "kubectl_manifest" "gpu_nodepool" {
  yaml_body = yamlencode({
    apiVersion = "karpenter.sh/v1"
    kind       = "NodePool"
    metadata = {
      name = "${var.name}-gpu"
    }
    spec = {
      template = {
        metadata = {
          labels = {
            "eks-alchemist.io/node-pool" = "gpu"
          }
        }
        spec = {
          nodeClassRef = {
            group = "karpenter.k8s.aws"
            kind  = "EC2NodeClass"
            name  = "${var.name}-gpu"
          }

          # GPU taint so only pods that explicitly tolerate it (KServe's
          # predictor pods, via the huggingface/vllm runtime's pod spec)
          # schedule onto these nodes.
          taints = [
            {
              key    = "nvidia.com/gpu"
              value  = "true"
              effect = "NoSchedule"
            }
          ]

          requirements = [
            {
              key      = "karpenter.sh/capacity-type"
              operator = "In"
              # on-demand by default: inference serves live traffic, and a
              # spot reclaim mid request degrades user facing latency. Switch
              # this to "spot" only for workloads that tolerate an eviction
              # with roughly a 2 minute interruption notice while serving.
              values = [var.capacity_type]
            },
            {
              key      = "karpenter.k8s.aws/instance-family"
              operator = "In"
              values   = [var.gpu_instance_family]
            },
            {
              key      = "kubernetes.io/arch"
              operator = "In"
              values   = ["amd64"]
            }
          ]
        }
      }

      limits = {
        cpu = "1000"
      }

      disruption = {
        # WhenEmptyOrUnderutilized lets Karpenter consolidate GPU nodes both
        # when fully idle and when underutilized relative to what's
        # scheduled, which matters here since KEDA scales predictor replicas
        # (and therefore GPU demand) up and down continuously.
        consolidationPolicy = "WhenEmptyOrUnderutilized"
        consolidateAfter    = "5m"
      }
    }
  })

  depends_on = [kubectl_manifest.gpu_ec2nodeclass]
}

# =============================================================================
# GPU Operator: driver lifecycle, device plugin, DCGM exporter, GFD
# =============================================================================

module "gpu_operator" {
  source = "../../../modules/gpu-operator"

  name = var.name

  enable_time_slicing   = var.enable_time_slicing
  time_slicing_replicas = var.time_slicing_replicas

  tags = var.tags

  depends_on = [kubectl_manifest.gpu_nodepool]
}

# =============================================================================
# Observability: kube-prometheus-stack + DCGM exporter ServiceMonitor,
# providing the DCGM_FI_DEV_GPU_UTIL series KEDA's Prometheus scaler queries.
# =============================================================================

module "observability" {
  source = "../../../modules/observability"

  name                    = var.name
  grafana_admin_password  = var.grafana_admin_password
  prometheus_retention    = var.prometheus_retention
  prometheus_storage_size = var.prometheus_storage_size

  tags = var.tags

  depends_on = [module.eks_cluster]
}

# =============================================================================
# Optional: Mountpoint for Amazon S3 CSI driver, for very large models where
# mounting the bucket beats a repeated cold storageUri pull per replica.
# See README for guidance on when to turn this on.
# =============================================================================

module "s3_mountpoint" {
  count  = var.enable_s3_model_cache ? 1 : 0
  source = "../../../modules/storage/s3-mountpoint"

  name         = var.name
  cluster_name = module.eks_cluster.cluster_name
  bucket_arn   = var.model_bucket_arn

  oidc_provider_arn = module.eks_cluster.oidc_provider_arn
  oidc_provider_url = module.eks_cluster.oidc_provider_url

  tags = var.tags

  # The add-on needs nodes to schedule onto.
  depends_on = [module.eks_cluster]
}

# =============================================================================
# cert-manager: required by Knative Serving's webhooks
# =============================================================================

# Installed as the community `cert-manager` EKS managed add-on (CRDs included)
# instead of a Helm chart, so EKS handles versioning and compatibility.
resource "aws_eks_addon" "cert_manager" {
  cluster_name                = module.eks_cluster.cluster_name
  addon_name                  = "cert-manager"
  resolve_conflicts_on_create = "OVERWRITE"
  resolve_conflicts_on_update = "OVERWRITE"

  tags = local.module_tags

  depends_on = [module.eks_cluster]
}

# =============================================================================
# Knative Serving: no official Helm chart, only pinned YAML release manifests.
# Fetched via data "http", split on document boundaries, applied as
# individual kubectl_manifest resources.
# =============================================================================

data "http" "knative_serving_crds" {
  url = "https://github.com/knative/serving/releases/download/${local.knative_serving_version}/serving-crds.yaml"
}

data "http" "knative_serving_core" {
  url = "https://github.com/knative/serving/releases/download/${local.knative_serving_version}/serving-core.yaml"
}

data "http" "kourier" {
  url = "https://github.com/knative/net-kourier/releases/download/${local.net_kourier_version}/kourier.yaml"
}

locals {
  knative_serving_crds_docs = [
    for doc in split("\n---\n", data.http.knative_serving_crds.response_body) : doc
    if trimspace(doc) != ""
  ]

  knative_serving_core_docs = [
    for doc in split("\n---\n", data.http.knative_serving_core.response_body) : doc
    if trimspace(doc) != ""
  ]

  kourier_docs = [
    for doc in split("\n---\n", data.http.kourier.response_body) : doc
    if trimspace(doc) != ""
  ]
}

resource "kubectl_manifest" "knative_serving_crds" {
  for_each = { for idx, doc in local.knative_serving_crds_docs : tostring(idx) => doc }

  yaml_body = each.value

  depends_on = [aws_eks_addon.cert_manager]
}

resource "kubectl_manifest" "knative_serving_core" {
  for_each = { for idx, doc in local.knative_serving_core_docs : tostring(idx) => doc }

  yaml_body = each.value

  depends_on = [kubectl_manifest.knative_serving_crds]
}

resource "kubectl_manifest" "kourier" {
  for_each = { for idx, doc in local.kourier_docs : tostring(idx) => doc }

  yaml_body = each.value

  depends_on = [kubectl_manifest.knative_serving_core]
}

# Point Knative's networking layer at Kourier. kubernetes_config_map_v1_data
# patches only this one key of the existing config-network ConfigMap that
# serving-core.yaml created, instead of Terraform owning the whole object.
resource "kubernetes_config_map_v1_data" "knative_config_network" {
  metadata {
    name      = "config-network"
    namespace = "knative-serving"
  }

  data = {
    "ingress-class" = "kourier.ingress.networking.knative.dev"
  }

  force = true

  depends_on = [kubectl_manifest.knative_serving_core, kubectl_manifest.kourier]
}

# =============================================================================
# KServe: official Helm charts, installed after Knative and cert-manager
# are ready.
# =============================================================================

resource "helm_release" "kserve_crd" {
  name             = "kserve-crd"
  repository       = "oci://ghcr.io/kserve/charts"
  chart            = "kserve-crd"
  version          = local.kserve_chart_version
  namespace        = "kserve"
  create_namespace = true

  depends_on = [
    kubernetes_config_map_v1_data.knative_config_network,
    aws_eks_addon.cert_manager,
  ]
}

resource "helm_release" "kserve" {
  name       = "kserve"
  repository = "oci://ghcr.io/kserve/charts"
  chart      = "kserve-resources"
  version    = local.kserve_chart_version
  namespace  = "kserve"

  values = [
    yamlencode({
      kserve = {
        controller = {
          deploymentMode = "Knative"
        }
      }
    })
  ]

  depends_on = [helm_release.kserve_crd]
}

# =============================================================================
# KEDA: event/metric driven autoscaler, scales the KServe predictor
# Deployment (via a ScaledObject applied from examples/) down to zero and
# back up based on DCGM GPU utilization.
# =============================================================================

resource "helm_release" "keda" {
  name             = "keda"
  repository       = "https://kedacore.github.io/charts"
  chart            = "keda"
  version          = local.keda_chart_version
  namespace        = "keda"
  create_namespace = true

  depends_on = [module.eks_cluster]
}

# =============================================================================
# AWS Load Balancer Controller: fronts Kourier's Service with an ALB/NLB.
# IRSA role built inline here since it is specific to this controller and
# this blueprint owns the trust policy scoping.
# =============================================================================

data "aws_iam_policy_document" "alb_controller_assume_role" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [module.eks_cluster.oidc_provider_arn]
    }

    condition {
      test     = "StringEquals"
      variable = "${module.eks_cluster.oidc_provider_url}:sub"
      values   = ["system:serviceaccount:${local.alb_controller_namespace}:${local.alb_controller_service_account}"]
    }

    condition {
      test     = "StringEquals"
      variable = "${module.eks_cluster.oidc_provider_url}:aud"
      values   = ["sts.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "alb_controller" {
  name               = "${var.name}-aws-lb-controller"
  assume_role_policy = data.aws_iam_policy_document.alb_controller_assume_role.json

  tags = local.module_tags
}

# Reasonably complete inline policy covering ELBv2, EC2 describe/security
# group, ACM, WAF, and Shield actions the controller needs. This is NOT a
# byte for byte copy of AWS's published iam_policy.json for the AWS Load
# Balancer Controller: diff this against the latest version at
# https://raw.githubusercontent.com/kubernetes-sigs/aws-load-balancer-controller/main/docs/install/iam_policy.json
# before relying on this in production.
data "aws_iam_policy_document" "alb_controller" {
  statement {
    sid    = "ReadOnly"
    effect = "Allow"
    actions = [
      "iam:CreateServiceLinkedRole",
      "ec2:DescribeAccountAttributes",
      "ec2:DescribeAddresses",
      "ec2:DescribeAvailabilityZones",
      "ec2:DescribeInternetGateways",
      "ec2:DescribeVpcs",
      "ec2:DescribeVpcPeeringConnections",
      "ec2:DescribeSubnets",
      "ec2:DescribeSecurityGroups",
      "ec2:DescribeInstances",
      "ec2:DescribeNetworkInterfaces",
      "ec2:DescribeTags",
      "ec2:GetCoipPoolUsage",
      "ec2:DescribeCoipPools",
      "elasticloadbalancing:DescribeLoadBalancers",
      "elasticloadbalancing:DescribeLoadBalancerAttributes",
      "elasticloadbalancing:DescribeListeners",
      "elasticloadbalancing:DescribeListenerCertificates",
      "elasticloadbalancing:DescribeSSLPolicies",
      "elasticloadbalancing:DescribeRules",
      "elasticloadbalancing:DescribeTargetGroups",
      "elasticloadbalancing:DescribeTargetGroupAttributes",
      "elasticloadbalancing:DescribeTargetHealth",
      "elasticloadbalancing:DescribeTags",
    ]
    resources = ["*"]
  }

  statement {
    sid    = "ACMAndWAFAndShieldRead"
    effect = "Allow"
    actions = [
      "acm:ListCertificates",
      "cognito-idp:DescribeUserPoolClient",
      "ec2:DescribeIpamPools",
      "ec2:DescribeRouteTables",
      "ec2:GetSecurityGroupsForVpc",
      "ec2:ValidateSecurityGroupQuotasForInterface",
      "elasticloadbalancing:DescribeCapacityReservation",
      "elasticloadbalancing:DescribeListenerAttributes",
      "elasticloadbalancing:DescribeTrustStores",
      "acm:DescribeCertificate",
      "iam:ListServerCertificates",
      "iam:GetServerCertificate",
      "waf-regional:GetWebACL",
      "waf-regional:GetWebACLForResource",
      "waf-regional:AssociateWebACL",
      "waf-regional:DisassociateWebACL",
      "wafv2:GetWebACL",
      "wafv2:GetWebACLForResource",
      "wafv2:AssociateWebACL",
      "wafv2:DisassociateWebACL",
      "shield:GetSubscriptionState",
      "shield:DescribeProtection",
      "shield:CreateProtection",
      "shield:DeleteProtection",
    ]
    resources = ["*"]
  }

  statement {
    sid    = "SecurityGroupWrite"
    effect = "Allow"
    actions = [
      "ec2:AuthorizeSecurityGroupIngress",
      "ec2:RevokeSecurityGroupIngress",
      "ec2:CreateSecurityGroup",
      "ec2:CreateTags",
      "ec2:DeleteTags",
      "ec2:DeleteSecurityGroup",
    ]
    resources = ["*"]
  }

  statement {
    sid    = "ELBv2Write"
    effect = "Allow"
    actions = [
      "elasticloadbalancing:CreateLoadBalancer",
      "elasticloadbalancing:CreateTargetGroup",
      "elasticloadbalancing:CreateListener",
      "elasticloadbalancing:DeleteListener",
      "elasticloadbalancing:CreateRule",
      "elasticloadbalancing:DeleteRule",
      "elasticloadbalancing:AddTags",
      "elasticloadbalancing:RemoveTags",
      "elasticloadbalancing:ModifyLoadBalancerAttributes",
      "elasticloadbalancing:SetIpAddressType",
      "elasticloadbalancing:SetSecurityGroups",
      "elasticloadbalancing:SetSubnets",
      "elasticloadbalancing:DeleteLoadBalancer",
      "elasticloadbalancing:ModifyTargetGroup",
      "elasticloadbalancing:ModifyTargetGroupAttributes",
      "elasticloadbalancing:DeleteTargetGroup",
      "elasticloadbalancing:RegisterTargets",
      "elasticloadbalancing:DeregisterTargets",
      "elasticloadbalancing:SetWebAcl",
      "elasticloadbalancing:ModifyListener",
      "elasticloadbalancing:AddListenerCertificates",
      "elasticloadbalancing:RemoveListenerCertificates",
      "elasticloadbalancing:ModifyRule",
      "elasticloadbalancing:ModifyCapacityReservation",
      "elasticloadbalancing:ModifyIpPools",
      "elasticloadbalancing:ModifyListenerAttributes",
      "elasticloadbalancing:SetRulePriorities",
    ]
    resources = ["*"]
  }
}

resource "aws_iam_role_policy" "alb_controller" {
  name   = "${var.name}-aws-lb-controller"
  role   = aws_iam_role.alb_controller.id
  policy = data.aws_iam_policy_document.alb_controller.json
}

resource "helm_release" "aws_load_balancer_controller" {
  name       = "aws-load-balancer-controller"
  repository = "https://aws.github.io/eks-charts"
  chart      = "aws-load-balancer-controller"
  version    = local.alb_controller_chart_version
  namespace  = local.alb_controller_namespace

  values = [
    yamlencode({
      clusterName = module.eks_cluster.cluster_name
      region      = var.region
      vpcId       = module.vpc.vpc_id

      serviceAccount = {
        create = true
        name   = local.alb_controller_service_account
        annotations = {
          "eks.amazonaws.com/role-arn" = aws_iam_role.alb_controller.arn
        }
      }
    })
  ]

  depends_on = [aws_iam_role_policy.alb_controller, module.eks_cluster]
}
