# Production Example Configuration
# This example demonstrates how to use the terraform-aws-eks module
# for a production-grade EKS cluster with GitOps

module "eks_platform" {
  source = "../.."

  # Project Configuration
  project_name = "acme-corp"
  environment  = "prod"
  aws_region   = "us-west-2"

  # Network Configuration
  vpc_cidr           = "10.0.0.0/16"
  availability_zones = ["us-west-2a", "us-west-2b", "us-west-2c"]

  # EKS Cluster
  kubernetes_version = "1.31"

  # API Endpoint Access - Restricted for production
  cluster_endpoint_public_access  = true
  cluster_endpoint_private_access = true
  cluster_endpoint_public_access_cidrs = [
    "203.0.113.0/24" # Replace with your office/VPN CIDR
  ]

  # Karpenter with production-grade NodePools
  enable_karpenter = true
  karpenter_node_pools = {
    general-purpose = {
      instance_family      = ["m6i", "m6a", "m7i"]
      instance_sizes       = ["large", "xlarge", "2xlarge"]
      capacity_type        = ["spot", "on-demand"]
      cpu_limits           = "500"
      memory_limits        = "1000Gi"
      enable_consolidation = true
    }
    compute-optimized = {
      instance_family      = ["c6i", "c7i"]
      instance_sizes       = ["2xlarge", "4xlarge", "8xlarge"]
      capacity_type        = ["on-demand"] # Production compute workloads on-demand
      cpu_limits           = "1000"
      memory_limits        = "2000Gi"
      enable_consolidation = true
    }
    memory-optimized = {
      instance_family      = ["r6i", "r7i"]
      instance_sizes       = ["xlarge", "2xlarge", "4xlarge"]
      capacity_type        = ["on-demand"]
      cpu_limits           = "500"
      memory_limits        = "4000Gi"
      enable_consolidation = false # Disable consolidation for stateful workloads
    }
  }

  # System node group - runs critical add-ons
  system_node_group = {
    instance_types = ["t3.large"]
    desired_size   = 3  # HA configuration
    min_size       = 3
    max_size       = 5
    disk_size      = 100
  }

  # GitOps Configuration
  gitops_repo_url      = "https://github.com/acme-corp/eks-gitops-config"
  gitops_repo_revision = "main"
  gitops_repo_path     = "bootstrap"

  # ArgoCD
  argocd_namespace = "argocd"
  # Store password in Secrets Manager:
  # aws secretsmanager create-secret --name acme-prod-argocd-admin \
  #   --secret-string '{"password":"SECURE_PASSWORD_HERE"}'
  argocd_admin_password_secret_arn = "arn:aws:secretsmanager:us-west-2:123456789012:secret:acme-prod-argocd-admin-abc123"

  # Observability - Full stack for production
  enable_prometheus = true
  enable_grafana    = true
  enable_loki       = true

  # Security - All enabled for production
  enable_kyverno                = true
  enable_external_secrets       = true
  enable_pod_security_standards = true

  # Platform Add-ons
  enable_aws_load_balancer_controller = true
  enable_external_dns                 = true
  enable_cert_manager                 = true

  # External DNS - manage specific domains
  external_dns_domain_filters = [
    "acme-corp.com",
    "apps.acme-corp.com"
  ]

  # Resource Tags
  tags = {
    Owner       = "Platform Engineering"
    CostCenter  = "Infrastructure"
    Compliance  = "SOC2"
    Environment = "Production"
    Backup      = "Required"
  }
}

# Outputs
output "cluster_name" {
  description = "EKS cluster name"
  value       = module.eks_platform.cluster_name
}

output "cluster_endpoint" {
  description = "EKS cluster endpoint"
  value       = module.eks_platform.cluster_endpoint
}

output "configure_kubectl" {
  description = "Command to configure kubectl"
  value       = module.eks_platform.configure_kubectl
}

output "access_argocd" {
  description = "Commands to access ArgoCD"
  value       = module.eks_platform.access_argocd
}

output "gitops_repository" {
  description = "GitOps repository URL"
  value       = module.eks_platform.gitops_repository_url
}
