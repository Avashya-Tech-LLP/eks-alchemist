output "node_iam_role_name" {
  description = "Name of the IAM role assumed by EC2 instances that Karpenter launches. Reference this from an EC2NodeClass's spec.role at the blueprint level."
  value       = aws_iam_role.node.name
}

output "node_iam_role_arn" {
  description = "ARN of the IAM role assumed by EC2 instances that Karpenter launches."
  value       = aws_iam_role.node.arn
}

output "instance_profile_name" {
  description = "Name of the IAM instance profile built from the node IAM role."
  value       = aws_iam_instance_profile.node.name
}

output "queue_name" {
  description = "Name of the SQS queue that receives spot interruption, rebalance recommendation, instance state-change, and AWS Health events for Karpenter's interruption handling."
  value       = aws_sqs_queue.interruption.name
}

output "karpenter_release_name" {
  description = "Name of the helm_release for the Karpenter controller chart."
  value       = helm_release.karpenter.name
}
