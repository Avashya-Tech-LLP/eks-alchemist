output "file_system_id" {
  description = "ID of the FSx for Lustre file system."
  value       = aws_fsx_lustre_file_system.this.id
}

output "file_system_dns_name" {
  description = "DNS name used to mount the FSx for Lustre file system."
  value       = aws_fsx_lustre_file_system.this.dns_name
}

output "mount_name" {
  description = "Mount name required as part of the Lustre client mount command."
  value       = aws_fsx_lustre_file_system.this.mount_name
}

output "csi_driver_addon_arn" {
  description = "ARN of the aws-fsx-csi-driver EKS managed add-on."
  value       = aws_eks_addon.fsx_csi_driver.arn
}
