output "namespace" {
  description = "Namespace where ArgoCD is installed"
  value       = kubernetes_namespace.argocd.metadata[0].name
}

output "argocd_server_service_name" {
  description = "Name of the ArgoCD server service"
  value       = "argocd-server"
}

output "argocd_server_url" {
  description = "URL to access ArgoCD server (via port-forward)"
  value       = "https://localhost:8080 (run: kubectl port-forward svc/argocd-server -n ${var.namespace} 8080:443)"
}

output "bootstrap_application_name" {
  description = "Name of the bootstrap Application"
  value       = "bootstrap"
}

output "gitops_repo_url" {
  description = "Git repository URL used for GitOps"
  value       = var.gitops_repo_url
}

output "gitops_repo_path" {
  description = "Path in Git repository for bootstrap ApplicationSets"
  value       = var.gitops_repo_path
}
