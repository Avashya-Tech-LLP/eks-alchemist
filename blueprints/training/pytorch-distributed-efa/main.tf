locals {
  blueprint_tags = merge(var.tags, { "eks-alchemist:blueprint" = "training/pytorch-distributed-efa" })

  # EFA requires every node in a training job to be co located in a single subnet/AZ.
  # The vpc module hands back one private subnet per AZ in var.azs order, so the first
  # one is used for both the EFA training node group and the FSx for Lustre file system
  # (FSx is single-AZ regardless, so co-locating it here is free and minimizes cross-AZ
  # data transfer between compute and storage).
  training_subnet_id = module.vpc.private_subnet_ids[0]

  # AL2023 managed node groups that supply their own launch template image_id are
  # treated by EKS as a "custom AMI" node group, which means nodeadm bootstrap user
  # data must be supplied explicitly rather than auto-generated. This is the standard
  # MIME multi part NodeConfig format documented for AL2023 EKS optimized AMIs.
  nodeadm_user_data = base64encode(<<-EOT
    MIME-Version: 1.0
    Content-Type: multipart/mixed; boundary="//"

    --//
    Content-Type: application/node.eks.aws

    apiVersion: node.eks.aws/v1alpha1
    kind: NodeConfig
    spec:
      cluster:
        name: ${module.eks_cluster.cluster_name}
        apiServerEndpoint: ${module.eks_cluster.cluster_endpoint}
        certificateAuthority: ${module.eks_cluster.cluster_certificate_authority_data}
        cidr: ${var.cluster_service_ipv4_cidr}

    --//--
  EOT
  )
}

# ---------------------------------------------------------------------------
# Foundation: VPC and EKS cluster (wired from modules/vpc and modules/eks-cluster)
# ---------------------------------------------------------------------------

module "vpc" {
  source = "../../../modules/vpc"

  name = var.name
  azs  = var.azs

  vpc_cidr = var.vpc_cidr

  tags = local.blueprint_tags
}

module "eks_cluster" {
  source = "../../../modules/eks-cluster"

  name               = var.name
  kubernetes_version = var.kubernetes_version
  vpc_id             = module.vpc.vpc_id
  private_subnet_ids = module.vpc.private_subnet_ids

  tags = local.blueprint_tags
}

# ---------------------------------------------------------------------------
# EFA training node group: EKS AL2023 accelerated AMI
# ---------------------------------------------------------------------------

data "aws_ssm_parameter" "eks_al2023_nvidia_ami" {
  name = "/aws/service/eks/optimized-ami/${var.kubernetes_version}/amazon-linux-2023/x86_64/nvidia/recommended/image_id"
}

# ---------------------------------------------------------------------------
# Cluster placement group: minimizes inter node latency and is required to
# co locate EFA enabled instances for low latency libfabric communication.
# ---------------------------------------------------------------------------

resource "aws_placement_group" "training" {
  name     = "${var.name}-efa-training-pg"
  strategy = "cluster"

  tags = merge(local.blueprint_tags, { Name = "${var.name}-efa-training-pg" })
}

# ---------------------------------------------------------------------------
# Security group for EFA enabled nodes: requires a self referencing allow-all
# rule between members, which is how EFA/libfabric establishes inter node
# connections. Also needs the same control plane <-> node rules the
# eks-cluster module's own node security group has, since this is a separate
# security group dedicated to the EFA node group.
# ---------------------------------------------------------------------------

resource "aws_security_group" "efa" {
  name        = "${var.name}-efa-training-sg"
  description = "Security group for ${var.name} EFA enabled training nodes."
  vpc_id      = module.vpc.vpc_id

  egress {
    description = "Allow all outbound traffic"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(local.blueprint_tags, { Name = "${var.name}-efa-training-sg" })
}

resource "aws_security_group_rule" "efa_self_all_traffic" {
  description       = "EFA requirement: allow all traffic between members of this security group for libfabric inter node communication."
  type              = "ingress"
  from_port         = 0
  to_port           = 0
  protocol          = "-1"
  security_group_id = aws_security_group.efa.id
  self              = true
}

resource "aws_security_group_rule" "efa_ingress_cluster" {
  description              = "Allow the cluster control plane to reach EFA training nodes (kubelet, webhooks)."
  type                     = "ingress"
  from_port                = 0
  to_port                  = 65535
  protocol                 = "-1"
  security_group_id        = aws_security_group.efa.id
  source_security_group_id = module.eks_cluster.cluster_security_group_id
}

resource "aws_security_group_rule" "cluster_ingress_efa" {
  description              = "Allow EFA training nodes to reach the cluster control plane API server."
  type                     = "ingress"
  from_port                = 443
  to_port                  = 443
  protocol                 = "tcp"
  security_group_id        = module.eks_cluster.cluster_security_group_id
  source_security_group_id = aws_security_group.efa.id
}

# ---------------------------------------------------------------------------
# Node IAM role for the EFA training node group
# ---------------------------------------------------------------------------

data "aws_iam_policy_document" "training_node_assume_role" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "training_node" {
  name               = "${var.name}-efa-training-node"
  assume_role_policy = data.aws_iam_policy_document.training_node_assume_role.json

  tags = local.blueprint_tags
}

resource "aws_iam_role_policy_attachment" "training_node_worker_policy" {
  role       = aws_iam_role.training_node.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKSWorkerNodePolicy"
}

resource "aws_iam_role_policy_attachment" "training_node_cni_policy" {
  role       = aws_iam_role.training_node.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKS_CNI_Policy"
}

resource "aws_iam_role_policy_attachment" "training_node_ecr_read_only" {
  role       = aws_iam_role.training_node.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEC2ContainerRegistryReadOnly"
}

resource "aws_iam_role_policy_attachment" "training_node_ssm_managed_instance_core" {
  role       = aws_iam_role.training_node.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

# ---------------------------------------------------------------------------
# Launch template: multiple EFA network interfaces, single subnet, cluster
# placement group. This is the AWS documented pattern for EFA on EKS; it is
# deliberately not expressed as a Karpenter EC2NodeClass (see README).
# ---------------------------------------------------------------------------

resource "aws_launch_template" "efa" {
  name_prefix   = "${var.name}-efa-training-"
  image_id      = data.aws_ssm_parameter.eks_al2023_nvidia_ami.value
  instance_type = var.instance_type
  user_data     = local.nodeadm_user_data

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 2
  }

  placement {
    group_name = aws_placement_group.training.name
  }

  # One network_interfaces block per EFA interface the instance type supports.
  # AWS's documented multi-card EFA pattern uses device_index = 0 on every
  # interface, distinguished by an incrementing network_card_index (this is
  # how p4d.24xlarge/p5.48xlarge expose interfaces across multiple physical
  # network cards; g5.8xlarge simply has one card/interface at index 0).
  dynamic "network_interfaces" {
    for_each = range(var.efa_interface_count)
    content {
      device_index          = 0
      network_card_index    = network_interfaces.value
      interface_type        = "efa"
      subnet_id             = local.training_subnet_id
      security_groups       = [aws_security_group.efa.id]
      delete_on_termination = true
    }
  }

  tag_specifications {
    resource_type = "instance"
    tags          = merge(local.blueprint_tags, { Name = "${var.name}-efa-training" })
  }

  tag_specifications {
    resource_type = "volume"
    tags          = merge(local.blueprint_tags, { Name = "${var.name}-efa-training" })
  }

  tags = local.blueprint_tags

  lifecycle {
    create_before_destroy = true
  }
}

# ---------------------------------------------------------------------------
# EFA training managed node group
# ---------------------------------------------------------------------------

resource "aws_eks_node_group" "efa" {
  cluster_name    = module.eks_cluster.cluster_name
  node_group_name = "${var.name}-efa-training"
  node_role_arn   = aws_iam_role.training_node.arn
  subnet_ids      = [local.training_subnet_id]
  capacity_type   = "ON_DEMAND"

  scaling_config {
    desired_size = var.desired_size
    min_size     = var.min_size
    max_size     = var.max_size
  }

  update_config {
    max_unavailable = 1
  }

  launch_template {
    id      = aws_launch_template.efa.id
    version = aws_launch_template.efa.latest_version
  }

  labels = {
    "eks-alchemist.io/node-pool" = "efa-training"
    "vpc.amazonaws.com/efa"      = "true"
  }

  tags = local.blueprint_tags

  depends_on = [
    aws_iam_role_policy_attachment.training_node_worker_policy,
    aws_iam_role_policy_attachment.training_node_cni_policy,
    aws_iam_role_policy_attachment.training_node_ecr_read_only,
    aws_security_group_rule.efa_ingress_cluster,
    aws_security_group_rule.cluster_ingress_efa,
  ]

  lifecycle {
    ignore_changes = [scaling_config[0].desired_size]
  }
}

# ---------------------------------------------------------------------------
# GPU Operator (modules/gpu-operator), default settings, no time slicing:
# training jobs use GPUs exclusively per job.
# ---------------------------------------------------------------------------

module "gpu_operator" {
  source = "../../../modules/gpu-operator"

  name = var.name
  tags = local.blueprint_tags
}

# ---------------------------------------------------------------------------
# AWS EFA Kubernetes device plugin: advertises vpc.amazonaws.com/efa as an
# allocatable resource on nodes with EFA interfaces attached.
# ---------------------------------------------------------------------------

resource "helm_release" "efa_device_plugin" {
  name       = "${var.name}-aws-efa-k8s-device-plugin"
  repository = "https://aws.github.io/eks-charts"
  chart      = "aws-efa-k8s-device-plugin"
  version    = "v0.5.35"
  namespace  = "kube-system"

  set = [
    {
      name  = "nodeSelector.eks-alchemist\\.io/node-pool"
      value = "efa-training"
    },
  ]

  depends_on = [aws_eks_node_group.efa]
}

# ---------------------------------------------------------------------------
# FSx for Lustre (modules/storage/fsx-lustre): training data and checkpoints,
# co located in the same single training subnet as the EFA node group.
# ---------------------------------------------------------------------------

module "fsx_lustre" {
  source = "../../../modules/storage/fsx-lustre"

  name           = var.name
  cluster_name   = module.eks_cluster.cluster_name
  vpc_id         = module.vpc.vpc_id
  subnet_id      = local.training_subnet_id
  vpc_cidr_block = module.vpc.vpc_cidr_block

  oidc_provider_arn = module.eks_cluster.oidc_provider_arn
  oidc_provider_url = module.eks_cluster.oidc_provider_url

  storage_capacity = var.fsx_storage_capacity
  deployment_type  = "PERSISTENT_2"

  tags = local.blueprint_tags

  # The add-on needs nodes to schedule onto.
  depends_on = [module.eks_cluster]
}

# ---------------------------------------------------------------------------
# Observability (modules/observability): GPU utilization monitoring during
# training runs via kube-prometheus-stack plus the DCGM exporter.
# ---------------------------------------------------------------------------

module "observability" {
  source = "../../../modules/observability"

  name                   = var.name
  grafana_admin_password = var.grafana_admin_password

  tags = local.blueprint_tags
}

# ---------------------------------------------------------------------------
# Kubeflow Trainer v2: official Helm chart. Installs the TrainJob, TrainingRuntime
# and ClusterTrainingRuntime CRDs, the controller, JobSet, and the
# `torch-distributed` ClusterTrainingRuntime that examples/trainjob-ddp.yaml uses.
# ---------------------------------------------------------------------------

resource "helm_release" "kubeflow_trainer" {
  name             = "kubeflow-trainer"
  repository       = "oci://ghcr.io/kubeflow/charts"
  chart            = "kubeflow-trainer"
  version          = var.trainer_chart_version
  namespace        = "kubeflow-system"
  create_namespace = true

  values = [
    yamlencode({
      runtimes = {
        torchDistributed = {
          enabled = true
        }
      }
    })
  ]

  depends_on = [module.eks_cluster]
}

# ---------------------------------------------------------------------------
# MPI Operator: provides the MPIJob CRD (kubeflow.org/v2beta1) used by the NCCL
# smoke test in examples/nccl-test-mpijob.yaml. Fetch the pinned release manifest
# and apply each document as its own kubectl_manifest resource, following the raw
# manifest pattern in CONVENTIONS.md.
# ---------------------------------------------------------------------------

data "http" "mpi_operator_manifest" {
  url = "https://github.com/kubeflow/mpi-operator/releases/download/${var.mpi_operator_version}/mpi-operator.yaml"
}

locals {
  mpi_operator_docs = [
    for doc in split("\n---\n", data.http.mpi_operator_manifest.response_body) :
    trimspace(doc) if trimspace(doc) != "" && trimspace(doc) != "---"
  ]
}

resource "kubectl_manifest" "mpi_operator" {
  for_each = { for idx, doc in local.mpi_operator_docs : tostring(idx) => doc }

  yaml_body = each.value

  depends_on = [module.eks_cluster]
}
