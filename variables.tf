# Project Configuration
variable "project_name" {
  description = "Project name used for resource naming and tagging"
  type        = string
}

variable "environment" {
  description = "Environment name (dev, staging, prod)"
  type        = string
  validation {
    condition     = contains(["dev", "staging", "prod"], var.environment)
    error_message = "Environment must be dev, staging, or prod."
  }
}

variable "aws_region" {
  description = "AWS region for all resources"
  type        = string
  default     = "us-west-2"
}

# Networking Configuration
variable "vpc_cidr" {
  description = "CIDR block for VPC"
  type        = string
  default     = "10.0.0.0/16"
}

variable "availability_zones" {
  description = "List of availability zones"
  type        = list(string)
  default     = ["us-west-2a", "us-west-2b", "us-west-2c"]
}

# EKS Cluster Configuration
variable "kubernetes_version" {
  description = "Kubernetes version for EKS cluster"
  type        = string
  default     = "1.31"
}

variable "cluster_endpoint_public_access" {
  description = "Enable public API server endpoint"
  type        = bool
  default     = true
}

variable "cluster_endpoint_private_access" {
  description = "Enable private API server endpoint"
  type        = bool
  default     = true
}

variable "cluster_endpoint_public_access_cidrs" {
  description = "List of CIDR blocks that can access the public API endpoint"
  type        = list(string)
  default     = ["0.0.0.0/0"] # SECURITY: Restrict this in production
}

# Karpenter Configuration
variable "enable_karpenter" {
  description = "Enable Karpenter for node autoscaling"
  type        = bool
  default     = true
}

variable "karpenter_node_pools" {
  description = "Karpenter NodePool configurations"
  type = map(object({
    instance_family     = list(string)
    instance_sizes      = list(string)
    capacity_type       = list(string) # on-demand, spot
    cpu_limits          = string
    memory_limits       = string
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
    compute-optimized = {
      instance_family      = ["c6i", "c6a", "c7i"]
      instance_sizes       = ["large", "xlarge", "2xlarge", "4xlarge"]
      capacity_type        = ["spot", "on-demand"]
      cpu_limits           = "200"
      memory_limits        = "400Gi"
      enable_consolidation = true
    }
    memory-optimized = {
      instance_family      = ["r6i", "r6a"]
      instance_sizes       = ["large", "xlarge", "2xlarge"]
      capacity_type        = ["on-demand"]
      cpu_limits           = "100"
      memory_limits        = "400Gi"
      enable_consolidation = true
    }
  }
}

# Managed Node Group for Critical System Pods
variable "system_node_group" {
  description = "Configuration for managed node group (critical system pods)"
  type = object({
    instance_types = list(string)
    desired_size   = number
    min_size       = number
    max_size       = number
    disk_size      = number
  })
  default = {
    instance_types = ["t3.medium"]
    desired_size   = 2
    min_size       = 2
    max_size       = 3
    disk_size      = 50
  }
}

# GitOps Configuration
variable "gitops_repo_url" {
  description = "Git repository URL for ArgoCD GitOps configuration"
  type        = string
}

variable "gitops_repo_revision" {
  description = "Git branch/tag for ArgoCD to track"
  type        = string
  default     = "main"
}

variable "gitops_repo_path" {
  description = "Path within Git repo for ApplicationSet manifests"
  type        = string
  default     = "bootstrap"
}

# ArgoCD Configuration
variable "argocd_namespace" {
  description = "Namespace for ArgoCD installation"
  type        = string
  default     = "argocd"
}

variable "argocd_admin_password_secret_arn" {
  description = "ARN of AWS Secrets Manager secret containing ArgoCD admin password"
  type        = string
  default     = ""
}

# Observability Configuration
variable "enable_prometheus" {
  description = "Enable Prometheus for metrics collection"
  type        = bool
  default     = true
}

variable "enable_grafana" {
  description = "Enable Grafana for visualization"
  type        = bool
  default     = true
}

variable "enable_loki" {
  description = "Enable Loki for log aggregation"
  type        = bool
  default     = true
}

# Security Configuration
variable "enable_kyverno" {
  description = "Enable Kyverno for policy enforcement"
  type        = bool
  default     = true
}

variable "enable_external_secrets" {
  description = "Enable External Secrets Operator"
  type        = bool
  default     = true
}

variable "enable_pod_security_standards" {
  description = "Enable Pod Security Standards enforcement"
  type        = bool
  default     = true
}

# Add-ons Configuration
variable "enable_aws_load_balancer_controller" {
  description = "Enable AWS Load Balancer Controller"
  type        = bool
  default     = true
}

variable "enable_external_dns" {
  description = "Enable External DNS for automatic DNS management"
  type        = bool
  default     = true
}

variable "enable_cert_manager" {
  description = "Enable Cert Manager for TLS certificate automation"
  type        = bool
  default     = true
}

variable "external_dns_domain_filters" {
  description = "List of domains that External DNS can manage"
  type        = list(string)
  default     = []
}

# Tagging
variable "tags" {
  description = "Additional tags for all resources"
  type        = map(string)
  default     = {}
}
