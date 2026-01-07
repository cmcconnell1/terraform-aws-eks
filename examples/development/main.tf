# Development Example Configuration
# This example demonstrates a cost-optimized development environment

module "eks_platform" {
  source = "../.."

  # Project Configuration
  project_name = "acme-corp"
  environment  = "dev"
  aws_region   = "us-west-2"

  # Network Configuration - Smaller CIDR for dev
  vpc_cidr           = "10.1.0.0/16"
  availability_zones = ["us-west-2a", "us-west-2b"]  # 2 AZs for dev

  # EKS Cluster
  kubernetes_version = "1.31"

  # API Endpoint Access - More permissive for dev
  cluster_endpoint_public_access       = true
  cluster_endpoint_private_access      = true
  cluster_endpoint_public_access_cidrs = ["0.0.0.0/0"]  # Open for dev (consider restricting)

  # Karpenter with cost-optimized NodePools
  enable_karpenter = true
  karpenter_node_pools = {
    general-purpose = {
      instance_family      = ["t3", "t3a"]  # Burstable instances for dev
      instance_sizes       = ["medium", "large"]
      capacity_type        = ["spot"]  # All spot for cost savings
      cpu_limits           = "50"
      memory_limits        = "100Gi"
      enable_consolidation = true
    }
  }

  # System node group - minimal for dev
  system_node_group = {
    instance_types = ["t3.medium"]
    desired_size   = 2
    min_size       = 2
    max_size       = 3
    disk_size      = 50
  }

  # GitOps Configuration
  gitops_repo_url      = "https://github.com/acme-corp/eks-gitops-config"
  gitops_repo_revision = "develop"  # Use develop branch for dev env
  gitops_repo_path     = "bootstrap"

  # ArgoCD
  argocd_namespace = "argocd"
  # Password in Secrets Manager (can use simpler password for dev)
  argocd_admin_password_secret_arn = "arn:aws:secretsmanager:us-west-2:123456789012:secret:acme-dev-argocd-admin-abc123"

  # Observability - Core only for dev
  enable_prometheus = true
  enable_grafana    = true
  enable_loki       = false  # Skip Loki in dev to save costs

  # Security - Enable but less strict policies
  enable_kyverno                = true
  enable_external_secrets       = true
  enable_pod_security_standards = false  # More permissive for dev

  # Platform Add-ons
  enable_aws_load_balancer_controller = true
  enable_external_dns                 = false  # Skip for dev
  enable_cert_manager                 = false  # Skip for dev

  # Resource Tags
  tags = {
    Owner       = "Development Team"
    CostCenter  = "Engineering"
    Environment = "Development"
    AutoShutdown = "Enabled"  # For cost optimization tools
  }
}

# Outputs
output "cluster_name" {
  value = module.eks_platform.cluster_name
}

output "configure_kubectl" {
  value = module.eks_platform.configure_kubectl
}

output "access_argocd" {
  value = module.eks_platform.access_argocd
}
