variable "cluster_name" {
  description = "Name of the EKS cluster"
  type        = string
}

variable "cluster_endpoint" {
  description = "Endpoint for EKS control plane"
  type        = string
}

variable "oidc_provider_arn" {
  description = "ARN of the OIDC provider for the EKS cluster"
  type        = string
}

variable "node_iam_role_name" {
  description = "Name prefix for the IAM role for Karpenter nodes"
  type        = string
  default     = "karpenter-node"
}

variable "karpenter_version" {
  description = "Version of Karpenter to install"
  type        = string
  default     = "1.0.6"
}

variable "enable_spot_termination_handling" {
  description = "Enable Spot instance termination handling via SQS and EventBridge"
  type        = bool
  default     = true
}

variable "node_pools" {
  description = "Configuration for Karpenter NodePools"
  type = map(object({
    instance_family      = list(string)
    instance_sizes       = list(string)
    capacity_type        = list(string)
    cpu_limits           = string
    memory_limits        = string
    enable_consolidation = bool
  }))
  default = {
    general-purpose = {
      instance_family      = ["t3", "t3a", "m6i", "m6a"]
      instance_sizes       = ["medium", "large", "xlarge", "2xlarge"]
      capacity_type        = ["spot", "on-demand"]
      cpu_limits           = "100"
      memory_limits        = "200Gi"
      enable_consolidation = true
    }
  }
}

variable "tags" {
  description = "Additional tags for resources"
  type        = map(string)
  default     = {}
}
