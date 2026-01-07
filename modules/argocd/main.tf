#------------------------------------------------------------------------------
# ArgoCD Module
# Installs ArgoCD and bootstraps GitOps workflow with ApplicationSets
#------------------------------------------------------------------------------

locals {
  argocd_values = yamlencode({
    global = {
      domain = "argocd.${var.cluster_name}.local"
    }

    controller = {
      replicas = 1  # Increase for HA in production
      metrics = {
        enabled = true
        serviceMonitor = {
          enabled = var.enable_prometheus_monitoring
        }
      }
      # Tolerations to run on system nodes
      tolerations = [{
        key      = "CriticalAddonsOnly"
        operator = "Exists"
        effect   = "NoSchedule"
      }]
      nodeSelector = {
        role = "system"
      }
    }

    server = {
      replicas = 2  # HA for server
      autoscaling = {
        enabled     = false  # Can enable for production
        minReplicas = 2
        maxReplicas = 5
      }
      metrics = {
        enabled = true
        serviceMonitor = {
          enabled = var.enable_prometheus_monitoring
        }
      }
      # Tolerations to run on system nodes
      tolerations = [{
        key      = "CriticalAddonsOnly"
        operator = "Exists"
        effect   = "NoSchedule"
      }]
      nodeSelector = {
        role = "system"
      }
      config = {
        "application.instanceLabelKey" = "argocd.argoproj.io/instance"
        "kustomize.buildOptions"       = "--enable-helm"
      }
    }

    repoServer = {
      replicas = 2  # HA for repo server
      autoscaling = {
        enabled     = false
        minReplicas = 2
        maxReplicas = 5
      }
      metrics = {
        enabled = true
        serviceMonitor = {
          enabled = var.enable_prometheus_monitoring
        }
      }
      # Tolerations to run on system nodes
      tolerations = [{
        key      = "CriticalAddonsOnly"
        operator = "Exists"
        effect   = "NoSchedule"
      }]
      nodeSelector = {
        role = "system"
      }
    }

    applicationSet = {
      replicas = 2  # HA for application set controller
      metrics = {
        enabled = true
        serviceMonitor = {
          enabled = var.enable_prometheus_monitoring
        }
      }
      # Tolerations to run on system nodes
      tolerations = [{
        key      = "CriticalAddonsOnly"
        operator = "Exists"
        effect   = "NoSchedule"
      }]
      nodeSelector = {
        role = "system"
      }
    }

    notifications = {
      enabled = var.enable_notifications
      argocdUrl = "https://argocd.${var.cluster_name}.local"
      metrics = {
        enabled = true
        serviceMonitor = {
          enabled = var.enable_prometheus_monitoring
        }
      }
    }

    dex = {
      enabled = false  # Enable for SSO integration
    }

    configs = {
      params = {
        "server.insecure" = true  # Using port-forward for POC
      }
      cm = {
        "timeout.reconciliation" = "180s"
        "application.resourceTrackingMethod" = "annotation"
      }
    }
  })
}

#------------------------------------------------------------------------------
# ArgoCD Namespace
#------------------------------------------------------------------------------
resource "kubernetes_namespace" "argocd" {
  metadata {
    name = var.namespace
    labels = {
      name = var.namespace
      "pod-security.kubernetes.io/enforce" = "privileged"
      "pod-security.kubernetes.io/audit"   = "privileged"
      "pod-security.kubernetes.io/warn"    = "privileged"
    }
  }
}

#------------------------------------------------------------------------------
# ArgoCD Helm Release
#------------------------------------------------------------------------------
resource "helm_release" "argocd" {
  name       = "argocd"
  repository = "https://argoproj.github.io/argo-helm"
  chart      = "argo-cd"
  version    = var.argocd_version
  namespace  = kubernetes_namespace.argocd.metadata[0].name

  values = [local.argocd_values]

  # Ensure ArgoCD doesn't self-manage during initial bootstrap
  set {
    name  = "server.configEnabled"
    value = "true"
  }

  depends_on = [kubernetes_namespace.argocd]
}

#------------------------------------------------------------------------------
# Bootstrap Application (App of Apps for ApplicationSets)
#------------------------------------------------------------------------------
resource "kubectl_manifest" "bootstrap_application" {
  yaml_body = yamlencode({
    apiVersion = "argoproj.io/v1alpha1"
    kind       = "Application"
    metadata = {
      name      = "bootstrap"
      namespace = var.namespace
      finalizers = [
        "resources-finalizer.argocd.argoproj.io"
      ]
    }
    spec = {
      project = "default"
      source = {
        repoURL        = var.gitops_repo_url
        targetRevision = var.gitops_repo_revision
        path           = var.gitops_repo_path
      }
      destination = {
        server    = "https://kubernetes.default.svc"
        namespace = var.namespace
      }
      syncPolicy = {
        automated = {
          prune    = true
          selfHeal = true
        }
        syncOptions = [
          "CreateNamespace=true"
        ]
        retry = {
          limit = 5
          backoff = {
            duration    = "5s"
            factor      = 2
            maxDuration = "3m"
          }
        }
      }
    }
  })

  depends_on = [helm_release.argocd]
}

#------------------------------------------------------------------------------
# ArgoCD Admin Password Secret (if provided)
#------------------------------------------------------------------------------
data "aws_secretsmanager_secret" "argocd_admin_password" {
  count = var.admin_password_secret_arn != "" ? 1 : 0
  arn   = var.admin_password_secret_arn
}

data "aws_secretsmanager_secret_version" "argocd_admin_password" {
  count     = var.admin_password_secret_arn != "" ? 1 : 0
  secret_id = data.aws_secretsmanager_secret.argocd_admin_password[0].id
}

resource "kubernetes_secret" "argocd_admin_password" {
  count = var.admin_password_secret_arn != "" ? 1 : 0

  metadata {
    name      = "argocd-secret"
    namespace = var.namespace
    labels = {
      "app.kubernetes.io/part-of" = "argocd"
    }
  }

  data = {
    "admin.password" = bcrypt(jsondecode(data.aws_secretsmanager_secret_version.argocd_admin_password[0].secret_string)["password"])
  }

  type = "Opaque"

  depends_on = [helm_release.argocd]
}

#------------------------------------------------------------------------------
# ApplicationSet for Platform Add-ons
# This will be managed by the GitOps repo, but we create a placeholder here
#------------------------------------------------------------------------------
resource "kubectl_manifest" "platform_addons_config" {
  yaml_body = yamlencode({
    apiVersion = "v1"
    kind       = "ConfigMap"
    metadata = {
      name      = "platform-addons-config"
      namespace = var.namespace
    }
    data = {
      addons = yamlencode(var.platform_addons)
    }
  })

  depends_on = [helm_release.argocd]
}
