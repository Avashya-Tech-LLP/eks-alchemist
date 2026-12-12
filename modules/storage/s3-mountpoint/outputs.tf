output "csi_driver_addon_arn" {
  description = "ARN of the aws-mountpoint-s3-csi-driver EKS managed add-on."
  value       = aws_eks_addon.s3_csi_driver.arn
}

output "iam_role_arn" {
  description = "ARN of the IRSA role used by the Mountpoint for Amazon S3 CSI driver's service account."
  value       = aws_iam_role.s3_csi_driver.arn
}
