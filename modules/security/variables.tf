variable "cluster_name" {
  description = "Name of the EKS cluster"
  type        = string
}

variable "oidc_provider_arn" {
  description = "ARN of the OIDC provider for the EKS cluster"
  type        = string
}

variable "vpc_id" {
  description = "VPC ID for security group rules"
  type        = string
}

variable "enable_aws_load_balancer_controller" {
  description = "Enable IAM role for AWS Load Balancer Controller"
  type        = bool
  default     = true
}

variable "enable_external_dns" {
  description = "Enable IAM role for External DNS"
  type        = bool
  default     = true
}

variable "enable_external_secrets" {
  description = "Enable IAM role for External Secrets Operator"
  type        = bool
  default     = true
}

variable "enable_cert_manager" {
  description = "Enable IAM role for Cert Manager"
  type        = bool
  default     = true
}

variable "external_dns_domain_filters" {
  description = "List of domains that External DNS can manage"
  type        = list(string)
  default     = []
}

variable "tags" {
  description = "Additional tags for resources"
  type        = map(string)
  default     = {}
}
