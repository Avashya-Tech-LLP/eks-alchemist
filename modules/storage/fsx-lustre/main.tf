locals {
  module_tag = { "eks-alchemist:module" = "storage/fsx-lustre" }

  csi_service_account_namespace = "kube-system"
  csi_service_account_name      = "fsx-csi-controller-sa"

  is_persistent = startswith(var.deployment_type, "PERSISTENT")
}

# --- Security group -----------------------------------------------------

resource "aws_security_group" "fsx_lustre" {
  name        = "${var.name}-fsx-lustre"
  description = "Allow Lustre client traffic from within the VPC to the ${var.name} FSx for Lustre file system."
  vpc_id      = var.vpc_id

  ingress {
    description = "Lustre management traffic (tcp)"
    from_port   = 988
    to_port     = 988
    protocol    = "tcp"
    cidr_blocks = [var.vpc_cidr_block]
  }

  ingress {
    description = "Lustre management traffic (udp)"
    from_port   = 988
    to_port     = 988
    protocol    = "udp"
    cidr_blocks = [var.vpc_cidr_block]
  }

  ingress {
    description = "Lustre data traffic (tcp)"
    from_port   = 1021
    to_port     = 1023
    protocol    = "tcp"
    cidr_blocks = [var.vpc_cidr_block]
  }

  ingress {
    description = "Lustre data traffic (udp)"
    from_port   = 1021
    to_port     = 1023
    protocol    = "udp"
    cidr_blocks = [var.vpc_cidr_block]
  }

  egress {
    description = "All outbound traffic"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(var.tags, local.module_tag, { Name = "${var.name}-fsx-lustre" })
}

# --- File system ---------------------------------------------------------

resource "aws_fsx_lustre_file_system" "this" {
  storage_capacity            = var.storage_capacity
  subnet_ids                  = [var.subnet_id]
  security_group_ids          = [aws_security_group.fsx_lustre.id]
  deployment_type             = var.deployment_type
  per_unit_storage_throughput = local.is_persistent ? var.per_unit_storage_throughput : null

  tags = merge(var.tags, local.module_tag, { Name = "${var.name}-fsx-lustre" })
}

# --- Optional S3 data repository associations -----------------------------
# Lazy-load training data in from S3 (auto import) and/or export checkpoints
# back out to S3 (auto export). These are independent, each gated by its own
# path variable, and mounted under distinct file system paths so both can be
# enabled at once without overlapping.

resource "aws_fsx_data_repository_association" "import" {
  count = var.s3_import_path != "" ? 1 : 0

  file_system_id       = aws_fsx_lustre_file_system.this.id
  data_repository_path = var.s3_import_path
  file_system_path     = "/data"

  s3 {
    auto_import_policy {
      events = ["NEW", "CHANGED", "DELETED"]
    }
  }
}

resource "aws_fsx_data_repository_association" "export" {
  count = var.s3_export_path != "" ? 1 : 0

  file_system_id       = aws_fsx_lustre_file_system.this.id
  data_repository_path = var.s3_export_path
  file_system_path     = "/checkpoints"

  s3 {
    auto_export_policy {
      events = ["NEW", "CHANGED", "DELETED"]
    }
  }
}

# --- IRSA role for the FSx CSI driver controller --------------------------

data "aws_iam_policy_document" "fsx_csi_trust" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [var.oidc_provider_arn]
    }

    condition {
      test     = "StringEquals"
      variable = "${var.oidc_provider_url}:sub"
      values   = ["system:serviceaccount:${local.csi_service_account_namespace}:${local.csi_service_account_name}"]
    }

    condition {
      test     = "StringEquals"
      variable = "${var.oidc_provider_url}:aud"
      values   = ["sts.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "fsx_csi_controller" {
  name               = "${var.name}-fsx-csi-controller"
  assume_role_policy = data.aws_iam_policy_document.fsx_csi_trust.json

  tags = merge(var.tags, local.module_tag)
}

# Matches AWS's documented IAM policy for the FSx CSI driver controller
# (https://github.com/kubernetes-sigs/aws-fsx-csi-driver docs/README.md).
data "aws_iam_policy_document" "fsx_csi_permissions" {
  statement {
    effect = "Allow"
    actions = [
      "fsx:CreateFileSystem",
      "fsx:DeleteFileSystem",
      "fsx:DescribeFileSystems",
      "fsx:TagResource",
    ]
    resources = ["*"]
  }
}

resource "aws_iam_role_policy" "fsx_csi_controller" {
  name   = "${var.name}-fsx-csi-controller"
  role   = aws_iam_role.fsx_csi_controller.id
  policy = data.aws_iam_policy_document.fsx_csi_permissions.json
}

# --- FSx CSI driver as an EKS managed add-on ------------------------------
# Installed as the `aws-fsx-csi-driver` managed add-on rather than a Helm chart,
# so EKS handles versioning and compatibility. The add-on's controller service
# account (kube-system/fsx-csi-controller-sa) is the one the IRSA role trusts.

resource "aws_eks_addon" "fsx_csi_driver" {
  cluster_name                = var.cluster_name
  addon_name                  = "aws-fsx-csi-driver"
  service_account_role_arn    = aws_iam_role.fsx_csi_controller.arn
  resolve_conflicts_on_create = "OVERWRITE"
  resolve_conflicts_on_update = "OVERWRITE"

  tags = merge(var.tags, local.module_tag)
}
