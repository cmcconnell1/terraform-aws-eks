# Cluster Outputs
output "cluster_id" {
  description = "EKS cluster ID"
  value       = module.eks_cluster.cluster_id
}

output "cluster_name" {
  description = "EKS cluster name"
  value       = module.eks_cluster.cluster_name
}

output "cluster_endpoint" {
  description = "Endpoint for EKS control plane"
  value       = module.eks_cluster.cluster_endpoint
}

output "cluster_security_group_id" {
  description = "Security group ID attached to the EKS cluster"
  value       = module.eks_cluster.cluster_security_group_id
}

output "cluster_iam_role_arn" {
  description = "IAM role ARN of the EKS cluster"
  value       = module.eks_cluster.cluster_iam_role_arn
}

output "cluster_certificate_authority_data" {
  description = "Base64 encoded certificate data required to communicate with the cluster"
  value       = module.eks_cluster.cluster_certificate_authority_data
  sensitive   = true
}

output "cluster_oidc_issuer_url" {
  description = "The URL on the EKS cluster OIDC Issuer"
  value       = module.eks_cluster.cluster_oidc_issuer_url
}

output "oidc_provider_arn" {
  description = "ARN of the OIDC Provider for EKS"
  value       = module.eks_cluster.oidc_provider_arn
}

# VPC Outputs
output "vpc_id" {
  description = "VPC ID"
  value       = module.eks_cluster.vpc_id
}

output "private_subnet_ids" {
  description = "List of private subnet IDs"
  value       = module.eks_cluster.private_subnet_ids
}

output "public_subnet_ids" {
  description = "List of public subnet IDs"
  value       = module.eks_cluster.public_subnet_ids
}

# Karpenter Outputs
output "karpenter_irsa_role_arn" {
  description = "ARN of the IAM role for Karpenter"
  value       = var.enable_karpenter ? module.karpenter[0].irsa_role_arn : null
}

output "karpenter_instance_profile_name" {
  description = "Name of the instance profile for Karpenter nodes"
  value       = var.enable_karpenter ? module.karpenter[0].instance_profile_name : null
}

output "karpenter_queue_name" {
  description = "Name of the SQS queue for Karpenter interruption handling"
  value       = var.enable_karpenter ? module.karpenter[0].queue_name : null
}

# ArgoCD Outputs
output "argocd_namespace" {
  description = "Namespace where ArgoCD is installed"
  value       = var.argocd_namespace
}

output "argocd_server_url" {
  description = "URL to access ArgoCD server (via port-forward or LoadBalancer)"
  value       = "https://localhost:8080 (use: kubectl port-forward svc/argocd-server -n ${var.argocd_namespace} 8080:443)"
}

# GitOps Repository Information
output "gitops_repository_url" {
  description = "Git repository URL used for GitOps"
  value       = var.gitops_repo_url
}

output "gitops_repository_path" {
  description = "Path in Git repository for bootstrap ApplicationSets"
  value       = var.gitops_repo_path
}

# Access Commands
output "configure_kubectl" {
  description = "Command to configure kubectl"
  value       = "aws eks update-kubeconfig --name ${module.eks_cluster.cluster_name} --region ${var.aws_region}"
}

output "access_argocd" {
  description = "Commands to access ArgoCD"
  value = <<-EOT
    # Port forward ArgoCD server:
    kubectl port-forward svc/argocd-server -n ${var.argocd_namespace} 8080:443

    # Get admin password:
    kubectl -n ${var.argocd_namespace} get secret argocd-initial-admin-secret -o jsonpath="{.data.password}" | base64 -d

    # Access UI:
    https://localhost:8080
  EOT
}

# Useful kubectl commands
output "useful_commands" {
  description = "Useful commands for cluster management"
  value = <<-EOT
    # View Karpenter nodes:
    kubectl get nodes -l karpenter.sh/nodepool

    # View Karpenter NodePools:
    kubectl get nodepools

    # View ArgoCD applications:
    kubectl get applications -n ${var.argocd_namespace}

    # View Kyverno policies:
    kubectl get clusterpolicies

    # View External Secrets:
    kubectl get externalsecrets -A

    # View all pods:
    kubectl get pods -A
  EOT
}
