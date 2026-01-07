variable "cluster_name" {
  description = "Name of the EKS cluster"
  type        = string
}

variable "cluster_endpoint" {
  description = "Endpoint for EKS control plane"
  type        = string
}

variable "cluster_ca_data" {
  description = "Base64 encoded certificate data for the cluster"
  type        = string
  sensitive   = true
}

variable "oidc_provider_arn" {
  description = "ARN of the OIDC provider for the EKS cluster"
  type        = string
}

variable "namespace" {
  description = "Kubernetes namespace for ArgoCD"
  type        = string
  default     = "argocd"
}

variable "argocd_version" {
  description = "Version of ArgoCD Helm chart"
  type        = string
  default     = "7.7.12"
}

variable "gitops_repo_url" {
  description = "Git repository URL for GitOps configuration"
  type        = string
}

variable "gitops_repo_revision" {
  description = "Git branch/tag for ArgoCD to track"
  type        = string
  default     = "main"
}

variable "gitops_repo_path" {
  description = "Path within Git repo for bootstrap ApplicationSets"
  type        = string
  default     = "bootstrap"
}

variable "admin_password_secret_arn" {
  description = "ARN of AWS Secrets Manager secret containing ArgoCD admin password"
  type        = string
  default     = ""
}

variable "enable_prometheus_monitoring" {
  description = "Enable Prometheus ServiceMonitor resources"
  type        = bool
  default     = true
}

variable "enable_notifications" {
  description = "Enable ArgoCD notifications controller"
  type        = bool
  default     = false
}

variable "platform_addons" {
  description = "Configuration for platform add-ons to be deployed via ArgoCD"
  type = map(object({
    enabled   = bool
    namespace = string
    values    = any
  }))
  default = {}
}

variable "tags" {
  description = "Additional tags for resources"
  type        = map(string)
  default     = {}
}
