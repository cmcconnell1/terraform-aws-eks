output "aws_load_balancer_controller_irsa_role_arn" {
  description = "ARN of the IAM role for AWS Load Balancer Controller"
  value       = var.enable_aws_load_balancer_controller ? aws_iam_role.aws_load_balancer_controller[0].arn : null
}

output "aws_load_balancer_controller_irsa_role_name" {
  description = "Name of the IAM role for AWS Load Balancer Controller"
  value       = var.enable_aws_load_balancer_controller ? aws_iam_role.aws_load_balancer_controller[0].name : null
}

output "external_dns_irsa_role_arn" {
  description = "ARN of the IAM role for External DNS"
  value       = var.enable_external_dns ? aws_iam_role.external_dns[0].arn : null
}

output "external_dns_irsa_role_name" {
  description = "Name of the IAM role for External DNS"
  value       = var.enable_external_dns ? aws_iam_role.external_dns[0].name : null
}

output "external_secrets_irsa_role_arn" {
  description = "ARN of the IAM role for External Secrets Operator"
  value       = var.enable_external_secrets ? aws_iam_role.external_secrets[0].arn : null
}

output "external_secrets_irsa_role_name" {
  description = "Name of the IAM role for External Secrets Operator"
  value       = var.enable_external_secrets ? aws_iam_role.external_secrets[0].name : null
}

output "cert_manager_irsa_role_arn" {
  description = "ARN of the IAM role for Cert Manager"
  value       = var.enable_cert_manager ? aws_iam_role.cert_manager[0].arn : null
}

output "cert_manager_irsa_role_name" {
  description = "Name of the IAM role for Cert Manager"
  value       = var.enable_cert_manager ? aws_iam_role.cert_manager[0].name : null
}
