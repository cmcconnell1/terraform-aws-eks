# Provider Configuration
provider "aws" {
  region = var.aws_region

  default_tags {
    tags = merge(
      {
        Project     = var.project_name
        Environment = var.environment
        ManagedBy   = "Terraform"
        Repository  = "terraform-aws-eks"
      },
      var.tags
    )
  }
}

# Local Variables
locals {
  cluster_name = "${var.project_name}-${var.environment}"

  common_tags = merge(
    {
      ClusterName = local.cluster_name
    },
    var.tags
  )
}

# Data Sources
data "aws_caller_identity" "current" {}
data "aws_partition" "current" {}

#------------------------------------------------------------------------------
# VPC Module
#------------------------------------------------------------------------------
module "vpc" {
  source  = "terraform-aws-modules/vpc/aws"
  version = "~> 5.0"

  name = "${local.cluster_name}-vpc"
  cidr = var.vpc_cidr

  azs             = var.availability_zones
  private_subnets = [for k, v in var.availability_zones : cidrsubnet(var.vpc_cidr, 4, k)]
  public_subnets  = [for k, v in var.availability_zones : cidrsubnet(var.vpc_cidr, 8, k + 48)]

  enable_nat_gateway   = true
  single_nat_gateway   = var.environment == "dev" ? true : false  # Cost optimization for dev
  enable_dns_hostnames = true
  enable_dns_support   = true

  # Kubernetes-specific tags for subnet discovery
  public_subnet_tags = {
    "kubernetes.io/role/elb"                    = "1"
    "kubernetes.io/cluster/${local.cluster_name}" = "shared"
  }

  private_subnet_tags = {
    "kubernetes.io/role/internal-elb"           = "1"
    "kubernetes.io/cluster/${local.cluster_name}" = "shared"
    # Karpenter discovery tags
    "karpenter.sh/discovery" = local.cluster_name
  }

  tags = local.common_tags
}

#------------------------------------------------------------------------------
# EKS Cluster Module
#------------------------------------------------------------------------------
module "eks_cluster" {
  source = "./modules/eks-cluster"

  cluster_name    = local.cluster_name
  cluster_version = var.kubernetes_version

  vpc_id          = module.vpc.vpc_id
  subnet_ids      = module.vpc.private_subnets
  control_plane_subnet_ids = module.vpc.private_subnets

  cluster_endpoint_public_access       = var.cluster_endpoint_public_access
  cluster_endpoint_private_access      = var.cluster_endpoint_private_access
  cluster_endpoint_public_access_cidrs = var.cluster_endpoint_public_access_cidrs

  # Enable IRSA (IAM Roles for Service Accounts)
  enable_irsa = true

  # Cluster encryption
  cluster_encryption_config = {
    resources        = ["secrets"]
    provider_key_arn = null # Will create KMS key if null
  }

  # Cluster logging
  cluster_enabled_log_types = ["api", "audit", "authenticator", "controllerManager", "scheduler"]

  # System managed node group for critical pods
  system_node_group = var.system_node_group

  # Pod Security Standards
  enable_pod_security_standards = var.enable_pod_security_standards

  tags = local.common_tags
}

#------------------------------------------------------------------------------
# Karpenter Module
#------------------------------------------------------------------------------
module "karpenter" {
  count  = var.enable_karpenter ? 1 : 0
  source = "./modules/karpenter"

  cluster_name    = module.eks_cluster.cluster_name
  cluster_endpoint = module.eks_cluster.cluster_endpoint
  oidc_provider_arn = module.eks_cluster.oidc_provider_arn

  node_iam_role_name = "${local.cluster_name}-karpenter-node"

  # Interruption handling (Spot termination)
  enable_spot_termination_handling = true

  # NodePool configurations
  node_pools = var.karpenter_node_pools

  tags = local.common_tags

  depends_on = [module.eks_cluster]
}

#------------------------------------------------------------------------------
# Security Module (IAM Roles for Add-ons)
#------------------------------------------------------------------------------
module "security" {
  source = "./modules/security"

  cluster_name      = module.eks_cluster.cluster_name
  oidc_provider_arn = module.eks_cluster.oidc_provider_arn
  vpc_id            = module.vpc.vpc_id

  # AWS Load Balancer Controller
  enable_aws_load_balancer_controller = var.enable_aws_load_balancer_controller

  # External DNS
  enable_external_dns = var.enable_external_dns
  external_dns_domain_filters = var.external_dns_domain_filters

  # External Secrets Operator
  enable_external_secrets = var.enable_external_secrets

  # Cert Manager
  enable_cert_manager = var.enable_cert_manager

  tags = local.common_tags

  depends_on = [module.eks_cluster]
}

#------------------------------------------------------------------------------
# ArgoCD Bootstrap Module
#------------------------------------------------------------------------------
module "argocd" {
  source = "./modules/argocd"

  cluster_name      = module.eks_cluster.cluster_name
  cluster_endpoint  = module.eks_cluster.cluster_endpoint
  cluster_ca_data   = module.eks_cluster.cluster_certificate_authority_data
  oidc_provider_arn = module.eks_cluster.oidc_provider_arn

  namespace = var.argocd_namespace

  # GitOps repository configuration
  gitops_repo_url      = var.gitops_repo_url
  gitops_repo_revision = var.gitops_repo_revision
  gitops_repo_path     = var.gitops_repo_path

  # Admin password (from Secrets Manager)
  admin_password_secret_arn = var.argocd_admin_password_secret_arn

  # Platform add-ons to bootstrap via ArgoCD
  platform_addons = {
    karpenter = {
      enabled   = var.enable_karpenter
      namespace = "karpenter"
      values = var.enable_karpenter ? {
        settings = {
          clusterName     = module.eks_cluster.cluster_name
          clusterEndpoint = module.eks_cluster.cluster_endpoint
          interruptionQueue = var.enable_karpenter ? module.karpenter[0].queue_name : ""
        }
        serviceAccount = {
          annotations = {
            "eks.amazonaws.com/role-arn" = var.enable_karpenter ? module.karpenter[0].irsa_role_arn : ""
          }
        }
      } : {}
    }

    kyverno = {
      enabled   = var.enable_kyverno
      namespace = "kyverno"
      values    = {}
    }

    external_secrets = {
      enabled   = var.enable_external_secrets
      namespace = "external-secrets"
      values = var.enable_external_secrets ? {
        serviceAccount = {
          annotations = {
            "eks.amazonaws.com/role-arn" = module.security.external_secrets_irsa_role_arn
          }
        }
      } : {}
    }

    aws_load_balancer_controller = {
      enabled   = var.enable_aws_load_balancer_controller
      namespace = "kube-system"
      values = var.enable_aws_load_balancer_controller ? {
        clusterName = module.eks_cluster.cluster_name
        serviceAccount = {
          annotations = {
            "eks.amazonaws.com/role-arn" = module.security.aws_load_balancer_controller_irsa_role_arn
          }
        }
      } : {}
    }

    external_dns = {
      enabled   = var.enable_external_dns
      namespace = "external-dns"
      values = var.enable_external_dns ? {
        serviceAccount = {
          annotations = {
            "eks.amazonaws.com/role-arn" = module.security.external_dns_irsa_role_arn
          }
        }
        domainFilters = var.external_dns_domain_filters
      } : {}
    }

    cert_manager = {
      enabled   = var.enable_cert_manager
      namespace = "cert-manager"
      values = var.enable_cert_manager ? {
        serviceAccount = {
          annotations = {
            "eks.amazonaws.com/role-arn" = module.security.cert_manager_irsa_role_arn
          }
        }
      } : {}
    }

    prometheus = {
      enabled   = var.enable_prometheus
      namespace = "monitoring"
      values    = {}
    }

    grafana = {
      enabled   = var.enable_grafana
      namespace = "monitoring"
      values    = {}
    }

    loki = {
      enabled   = var.enable_loki
      namespace = "monitoring"
      values    = {}
    }
  }

  tags = local.common_tags

  depends_on = [
    module.eks_cluster,
    module.karpenter,
    module.security
  ]
}

#------------------------------------------------------------------------------
# Kubernetes Provider Configuration (for post-cluster resources)
#------------------------------------------------------------------------------
data "aws_eks_cluster_auth" "cluster" {
  name = module.eks_cluster.cluster_name
}

provider "kubernetes" {
  host                   = module.eks_cluster.cluster_endpoint
  cluster_ca_certificate = base64decode(module.eks_cluster.cluster_certificate_authority_data)
  token                  = data.aws_eks_cluster_auth.cluster.token
}

provider "helm" {
  kubernetes {
    host                   = module.eks_cluster.cluster_endpoint
    cluster_ca_certificate = base64decode(module.eks_cluster.cluster_certificate_authority_data)
    token                  = data.aws_eks_cluster_auth.cluster.token
  }
}

provider "kubectl" {
  host                   = module.eks_cluster.cluster_endpoint
  cluster_ca_certificate = base64decode(module.eks_cluster.cluster_certificate_authority_data)
  token                  = data.aws_eks_cluster_auth.cluster.token
  load_config_file       = false
}
