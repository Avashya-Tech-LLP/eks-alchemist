locals {
  module_tag = { "eks-alchemist:module" = "storage/s3-mountpoint" }

  csi_service_account_namespace = "kube-system"
  csi_service_account_name      = "s3-csi-driver-sa"
}

# --- IRSA role for the Mountpoint for Amazon S3 CSI driver -----------------

data "aws_iam_policy_document" "s3_csi_trust" {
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

resource "aws_iam_role" "s3_csi_driver" {
  name               = "${var.name}-s3-csi-driver"
  assume_role_policy = data.aws_iam_policy_document.s3_csi_trust.json

  tags = merge(var.tags, local.module_tag)
}

# Scoped read/write to exactly the bucket passed in via var.bucket_arn, per AWS's
# documented Mountpoint for Amazon S3 CSI driver IAM policy.
data "aws_iam_policy_document" "s3_csi_permissions" {
  statement {
    effect    = "Allow"
    actions   = ["s3:ListBucket"]
    resources = [var.bucket_arn]
  }

  statement {
    effect = "Allow"
    actions = [
      "s3:GetObject",
      "s3:PutObject",
      "s3:DeleteObject",
      "s3:AbortMultipartUpload",
      "s3:ListMultipartUploadParts",
    ]
    resources = ["${var.bucket_arn}/*"]
  }
}

resource "aws_iam_role_policy" "s3_csi_driver" {
  name   = "${var.name}-s3-csi-driver"
  role   = aws_iam_role.s3_csi_driver.id
  policy = data.aws_iam_policy_document.s3_csi_permissions.json
}

# --- Mountpoint for Amazon S3 CSI driver Helm release -----------------------

# The Mountpoint for Amazon S3 CSI driver runs as an EKS managed add-on rather
# than a Helm chart, so EKS handles versioning and compatibility. The IRSA role
# above trusts the add-on's node service account (kube-system/s3-csi-driver-sa).
resource "aws_eks_addon" "s3_csi_driver" {
  cluster_name                = var.cluster_name
  addon_name                  = "aws-mountpoint-s3-csi-driver"
  service_account_role_arn    = aws_iam_role.s3_csi_driver.arn
  resolve_conflicts_on_create = "OVERWRITE"
  resolve_conflicts_on_update = "OVERWRITE"

  tags = merge(var.tags, local.module_tag)
}
