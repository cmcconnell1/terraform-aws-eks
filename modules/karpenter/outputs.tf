output "irsa_role_arn" {
  description = "ARN of the IAM role for Karpenter controller"
  value       = aws_iam_role.karpenter_controller.arn
}

output "irsa_role_name" {
  description = "Name of the IAM role for Karpenter controller"
  value       = aws_iam_role.karpenter_controller.name
}

output "node_iam_role_arn" {
  description = "ARN of the IAM role for Karpenter nodes"
  value       = aws_iam_role.node.arn
}

output "node_iam_role_name" {
  description = "Name of the IAM role for Karpenter nodes"
  value       = aws_iam_role.node.name
}

output "instance_profile_name" {
  description = "Name of the instance profile for Karpenter nodes"
  value       = aws_iam_instance_profile.node.name
}

output "instance_profile_arn" {
  description = "ARN of the instance profile for Karpenter nodes"
  value       = aws_iam_instance_profile.node.arn
}

output "queue_name" {
  description = "Name of the SQS queue for interruption handling"
  value       = var.enable_spot_termination_handling ? aws_sqs_queue.karpenter[0].name : null
}

output "queue_arn" {
  description = "ARN of the SQS queue for interruption handling"
  value       = var.enable_spot_termination_handling ? aws_sqs_queue.karpenter[0].arn : null
}

output "namespace" {
  description = "Kubernetes namespace where Karpenter is installed"
  value       = helm_release.karpenter.namespace
}
