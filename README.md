# Enterprise EKS GitOps Platform

POC AWS EKS platform with GitOps, built using Terraform and industry best practices.

---

## Table of Contents

### Quick Links
- [Quick Start](#quick-start) - Deploy in 5 steps
- [Getting Started Guide](./docs/GETTING_STARTED.md) - Fast-track deployment (<1 hour)
- [Project Summary](./docs/PROJECT_SUMMARY.md) - What's built and next steps

### Documentation
- **Architecture & Design**
  - [Project Architecture](./docs/PROJECT_ARCHITECTURE.md) - Detailed design decisions and architecture
  - [Component Diagram](#architecture) - High-level overview (below)
  - [Karpenter NodePools](#karpenter-node-pools) - Autoscaling strategy

- **Security**
  - [Secrets Management](./docs/SECRETS_MANAGEMENT.md) - IRSA, rotation, no long-lived credentials
  - [Security Layers](#security) - Defense-in-depth (below)
  - [Best Practices](./CLAUDE.md) - Development guidelines

- **Operations**
  - [Deployment Runbook](./docs/runbooks/DEPLOYMENT.md) - Step-by-step deployment guide
  - [CI/CD Pipeline](./docs/CI_CD_PIPELINE.md) - GitHub Actions with OIDC and branch gating
  - [Documentation Audit](./docs/DOCUMENTATION_AUDIT.md) - Accuracy verification

- **Reference**
  - [Configuration Variables](#configuration-reference) - All variables explained
  - [Outputs](#outputs) - Cluster access and information
  - [Examples](#usage) - Production and development configs
  - [Changelog](./CHANGELOG.md) - Version history

---

## Overview

This project provides a secure, scalable, and fully automated Kubernetes platform on AWS EKS with:

- **GitOps-first architecture** using ArgoCD with ApplicationSets
- **Intelligent autoscaling** with Karpenter (Spot + On-Demand optimization)
- **Security hardening** with Kyverno, Pod Security Standards, and IRSA
- **Complete observability** with Prometheus, Grafana, and Loki
- **Enterprise-grade** networking, secrets management, and policy enforcement

### Key Features

| Feature | Technology | Purpose |
|---------|-----------|---------|
| Infrastructure as Code | Terraform | Repeatable, version-controlled infrastructure |
| Continuous Deployment | ArgoCD | GitOps-based application delivery |
| Autoscaling | Karpenter | Cost-optimized, intelligent node provisioning |
| Policy Enforcement | Kyverno | Security policies, validation, mutation |
| Secrets Management | External Secrets Operator + AWS Secrets Manager | Secure secret injection |
| Observability | Prometheus, Grafana, Loki | Metrics, visualization, log aggregation |
| Networking | AWS VPC CNI, Load Balancer Controller | High-performance, AWS-native networking |
| DNS Management | External DNS | Automatic DNS record management |
| Certificate Management | Cert Manager | Automated TLS certificate provisioning |

---

## Architecture

This project implements a **two-repository pattern**:

1. **terraform-aws-eks** (this repo): Infrastructure as Code
   - EKS cluster provisioning
   - VPC, IAM, security configuration
   - Platform add-ons bootstrap

2. **eks-gitops-config** (separate repo): GitOps manifests
   - ArgoCD Applications and ApplicationSets
   - Helm values and Kustomize overlays
   - Application workload definitions

For detailed architecture information, see [Project Architecture](./docs/PROJECT_ARCHITECTURE.md)

### Component Diagram

```
┌─────────────────────────────────────────────────────────────┐
│                      AWS Cloud                               │
│  ┌───────────────────────────────────────────────────────┐  │
│  │ VPC (10.0.0.0/16)                                     │  │
│  │  ┌─────────────────┐  ┌─────────────────┐            │  │
│  │  │ Public Subnets  │  │ Private Subnets │            │  │
│  │  │ - NAT Gateway   │  │ - EKS Nodes     │            │  │
│  │  │ - Load Balancers│  │ - Pods          │            │  │
│  │  └─────────────────┘  └─────────────────┘            │  │
│  │                                                        │  │
│  │  ┌──────────────────────────────────────────────┐    │  │
│  │  │ EKS Control Plane (AWS Managed)              │    │  │
│  │  └──────────────────────────────────────────────┘    │  │
│  │                                                        │  │
│  │  ┌──────────────────────────────────────────────┐    │  │
│  │  │ Worker Nodes                                  │    │  │
│  │  │  ┌────────────────┐  ┌─────────────────────┐ │    │  │
│  │  │  │ System Nodes   │  │ Karpenter Nodes     │ │    │  │
│  │  │  │ (Managed)      │  │ (Dynamically Scaled)│ │    │  │
│  │  │  │ - ArgoCD       │  │ - App Workloads     │ │    │  │
│  │  │  │ - Kyverno      │  │ - Batch Jobs        │ │    │  │
│  │  │  │ - Observability│  │                     │ │    │  │
│  │  │  └────────────────┘  └─────────────────────┘ │    │  │
│  │  └──────────────────────────────────────────────┘    │  │
│  └────────────────────────────────────────────────────┘  │
│                                                           │
│  ┌─────────────────┐  ┌──────────────┐  ┌─────────────┐ │
│  │ AWS Secrets     │  │ EventBridge  │  │ SQS Queue   │ │
│  │ Manager         │  │ (Spot Int.)  │  │ (Karpenter) │ │
│  └─────────────────┘  └──────────────┘  └─────────────┘ │
└───────────────────────────────────────────────────────────┘
                           ▲
                           │ GitOps Sync
                           │
                ┌──────────┴──────────┐
                │ GitOps Repository   │
                │ (GitHub/GitLab)     │
                │ - ApplicationSets   │
                │ - Helm Charts       │
                │ - Kustomize         │
                └─────────────────────┘
```

---

## Quick Start

**Want to deploy immediately?** See **[Getting Started Guide](./docs/GETTING_STARTED.md)** for a fast-track deployment guide.

### Prerequisites

- AWS account with appropriate permissions
- Terraform >= 1.5
- kubectl
- AWS CLI
- helm

### Deployment (5 steps)

**Note:** This is a simplified overview. See [Getting Started Guide](./docs/GETTING_STARTED.md) for detailed instructions.

1. **Clone this repository**
   ```bash
   git clone https://github.com/your-org/terraform-aws-eks.git
   cd terraform-aws-eks
   ```

2. **Create your GitOps repository**
   - See [GitOps Repository Setup](#gitops-repository-setup) below

3. **Configure variables**
   ```bash
   cp terraform.tfvars.example terraform.tfvars
   # Edit terraform.tfvars with your values
   ```

4. **Deploy infrastructure**
   ```bash
   terraform init
   terraform plan
   terraform apply
   ```

5. **Access your cluster**
   ```bash
   aws eks update-kubeconfig --name $(terraform output -raw cluster_name) --region us-west-2
   kubectl get nodes
   ```

For detailed deployment instructions, see [Deployment Runbook](./docs/runbooks/DEPLOYMENT.md)

---

## GitOps Repository Setup

Before deploying, create a GitOps repository with this structure:

```
eks-gitops-config/
├── bootstrap/
│   ├── applicationsets/
│   │   ├── platform-addons.yaml
│   │   ├── observability.yaml
│   │   └── applications.yaml
│   └── projects/
│       └── default.yaml
├── platform-addons/
│   ├── karpenter/
│   ├── kyverno/
│   ├── external-secrets/
│   ├── aws-load-balancer-controller/
│   ├── external-dns/
│   └── cert-manager/
├── observability/
│   ├── prometheus/
│   ├── grafana/
│   └── loki/
└── applications/
    └── [your-apps]/
```

**Minimal bootstrap ApplicationSet example:**

```yaml
# bootstrap/applicationsets/platform-addons.yaml
apiVersion: argoproj.io/v1alpha1
kind: ApplicationSet
metadata:
  name: platform-addons
  namespace: argocd
spec:
  generators:
    - list:
        elements:
          - name: karpenter
            namespace: karpenter
          - name: kyverno
            namespace: kyverno
  template:
    metadata:
      name: '{{name}}'
    spec:
      project: default
      source:
        repoURL: https://github.com/your-org/eks-gitops-config
        targetRevision: main
        path: 'platform-addons/{{name}}'
      destination:
        server: https://kubernetes.default.svc
        namespace: '{{namespace}}'
      syncPolicy:
        automated:
          prune: true
          selfHeal: true
        syncOptions:
          - CreateNamespace=true
```

---

## Usage

### As a Terraform Module

This project is designed as a **hybrid module** - use it directly or consume it as a module:

```hcl
module "eks_platform" {
  source = "github.com/your-org/terraform-aws-eks"

  project_name = "my-company"
  environment  = "prod"
  aws_region   = "us-west-2"

  vpc_cidr           = "10.0.0.0/16"
  availability_zones = ["us-west-2a", "us-west-2b", "us-west-2c"]

  kubernetes_version = "1.31"

  gitops_repo_url = "https://github.com/my-org/eks-gitops-config"

  enable_karpenter  = true
  enable_kyverno    = true
  enable_prometheus = true

  tags = {
    Owner = "Platform Team"
  }
}
```

### Examples

- **Production environment:** [examples/production/](./examples/production/)
- **Development environment:** [examples/development/](./examples/development/)

---

## Karpenter Node Pools

This project configures multiple Karpenter NodePools for different workload types:

| NodePool | Instance Types | Capacity | Use Case |
|----------|---------------|----------|----------|
| `general-purpose` | t3, m6i, m6a | 70% Spot, 30% On-Demand | Stateless apps, web services |
| `compute-optimized` | c6i, c6a, c7i | 50% Spot, 50% On-Demand | CPU-intensive processing |
| `memory-optimized` | r6i, r6a | 100% On-Demand | In-memory caching, databases |
| `spot-optimized` | Diversified | 100% Spot | Fault-tolerant batch jobs |

**Best Practices Implemented:**
- Automatic consolidation (bin-packing and rightsizing)
- Spot diversification across instance types
- Resource limits per NodePool
- Pod Disruption Budgets for graceful termination

To customize NodePools, edit the `karpenter_node_pools` variable in `terraform.tfvars`.

---

## Security

**For complete security documentation, see [Secrets Management](./docs/SECRETS_MANAGEMENT.md)**

This project implements defense-in-depth security with **NO long-lived credentials**:

### Layer 1: AWS IAM & Network (Short-Term Credentials Only)
- **IRSA (IAM Roles for Service Accounts)** - All AWS access uses 1-hour auto-rotating tokens
- **NO static AWS credentials** - No Access Keys/Secret Keys anywhere in the cluster
- Private subnets for EKS nodes
- Security groups with minimal required access
- See [docs/SECRETS_MANAGEMENT.md](./docs/SECRETS_MANAGEMENT.md) for detailed credential strategy

### Layer 2: Kubernetes RBAC
- Namespace isolation
- Least-privilege service accounts
- No default token mounting

### Layer 3: Pod Security
- Pod Security Standards (restricted profile)
- Kyverno policies block privileged containers
- Required read-only root filesystem
- Mandatory resource limits

### Layer 4: Network Security
- VPC CNI Network Policies (deny-all default)
- Namespace-level ingress/egress rules

### Layer 5: Secrets Management
- No secrets in Git
- AWS Secrets Manager as source of truth
- External Secrets Operator for synchronization
- Encrypted at rest (EKS encryption)

### Layer 6: Supply Chain
- Image scanning before deployment
- Kyverno image verification
- Allowed registry enforcement

For security best practices, see [Development Guidelines](./CLAUDE.md)

---

## Observability

The platform includes a complete observability stack:

### Metrics (Prometheus)
- Cluster and node metrics
- Pod resource usage
- Karpenter autoscaling metrics
- Application custom metrics

### Visualization (Grafana)
- Pre-configured dashboards
- Cluster overview
- Node utilization
- Application performance

### Logs (Loki)
- Centralized log aggregation
- Namespace-based log streams
- Integration with Grafana

### Distributed Tracing (Tempo) - Future
- Optional add-on for production environments

---

## Cost Optimization

Expected savings compared to all On-Demand configuration:

| Optimization | Savings |
|--------------|---------|
| Karpenter consolidation | 30-40% |
| Spot instance usage (70% of fleet) | 60-70% on spot nodes |
| Right-sizing | 15-25% |
| **Total estimated savings** | **50-60%** |

**Cost monitoring:**
- Karpenter metrics for node efficiency
- AWS Cost Explorer with resource tags
- Optional: Kubecost for granular cost visibility

---

## Scaling Path

| Capability | POC | Production | Enterprise |
|------------|-----|------------|------------|
| Clusters | Single dev | Dev + Staging + Prod | Multi-region, multi-account |
| GitOps | ApplicationSets | Environment-specific | Multi-cluster ApplicationSets |
| Observability | Prometheus + Grafana + Loki | + Tempo, AlertManager | + Thanos (long-term storage) |
| Security | Baseline policies | + Admission webhooks | + Falco (runtime security) |
| DR/HA | Single AZ | Multi-AZ | Multi-region active-active |
| Crossplane | Not implemented | Evaluate | Multi-cloud abstractions |

---

## Configuration Reference

### Key Variables

| Variable | Description | Default | Required |
|----------|-------------|---------|----------|
| `project_name` | Project name for resource naming | - | Yes |
| `environment` | Environment (dev/staging/prod) | - | Yes |
| `aws_region` | AWS region | `us-west-2` | No |
| `kubernetes_version` | EKS Kubernetes version | `1.31` | No |
| `gitops_repo_url` | GitOps repository URL | - | Yes |
| `enable_karpenter` | Enable Karpenter | `true` | No |
| `enable_kyverno` | Enable Kyverno | `true` | No |
| `enable_prometheus` | Enable Prometheus | `true` | No |

For complete variable reference, see [variables.tf](./variables.tf)

### Outputs

| Output | Description |
|--------|-------------|
| `cluster_name` | EKS cluster name |
| `cluster_endpoint` | EKS API endpoint |
| `configure_kubectl` | Command to configure kubectl |
| `access_argocd` | Commands to access ArgoCD UI |

For complete output reference, see [outputs.tf](./outputs.tf)

---

## Documentation Index

All documentation is organized in the [`docs/`](./docs/) directory. See the [Table of Contents](#table-of-contents) at the top of this file for quick navigation.

### Core Documents

| Document | Description | Audience |
|----------|-------------|----------|
| [Getting Started](./docs/GETTING_STARTED.md) | Fast-track deployment (<1 hour) | New users, DevOps |
| [Project Summary](./docs/PROJECT_SUMMARY.md) | What's built, what's next | Everyone |
| [Project Architecture](./docs/PROJECT_ARCHITECTURE.md) | Design decisions, tech stack | Architects, Leads |
| [Secrets Management](./docs/SECRETS_MANAGEMENT.md) | IRSA, rotation, security | DevOps, Security |
| [CI/CD Pipeline](./docs/CI_CD_PIPELINE.md) | GitHub Actions, gating | DevOps, Platform |
| [Deployment Runbook](./docs/runbooks/DEPLOYMENT.md) | Step-by-step deployment | DevOps, Operators |
| [Documentation Audit](./docs/DOCUMENTATION_AUDIT.md) | Accuracy verification | Maintainers |

### Reference Documents

| Document | Description |
|----------|-------------|
| [CHANGELOG](./CHANGELOG.md) | Version history and changes |
| [Development Guidelines](./CLAUDE.md) | Code standards, best practices |

---

## Roadmap

### Phase 1: POC (Current)
- [x] Core EKS cluster with secure defaults
- [x] Karpenter with multiple NodePools
- [x] ArgoCD with ApplicationSet bootstrap
- [x] Basic observability (Prometheus, Grafana, Loki)
- [x] Kyverno baseline policies
- [x] External Secrets Operator
- [ ] Complete GitOps repository templates
- [ ] Kyverno policy library

### Phase 2: Production Hardening
- [ ] Multi-environment deployment (dev/staging/prod)
- [ ] Backup and restore (Velero)
- [ ] Advanced monitoring and alerting
- [ ] Security scanning (Trivy, Falco)
- [ ] Service mesh evaluation (Istio/Linkerd)
- [ ] Cost analysis dashboard (Kubecost)

### Phase 3: Enterprise Scale
- [ ] Multi-cluster ApplicationSets
- [ ] Hub-and-spoke architecture
- [ ] Crossplane integration
- [ ] Self-service developer platform
- [ ] Advanced observability (Tempo, Thanos)
- [ ] Multi-region DR

---

## Contributing

This project follows enterprise development standards. See [CLAUDE.md](./CLAUDE.md) for:
- Code style and standards
- Security requirements
- Git workflow
- AI assistant guidelines

---

## Support

For issues, questions, or contributions:
- **Issues:** [GitHub Issues](https://github.com/your-org/terraform-aws-eks/issues)
- **Discussions:** [GitHub Discussions](https://github.com/your-org/terraform-aws-eks/discussions)
- **Documentation:** See [docs/](./docs/) directory

---

## License

[Your License Here]

---

## Acknowledgments

This project builds on best practices from:
- [AWS EKS Best Practices Guide](https://aws.github.io/aws-eks-best-practices/)
- [aws-ia/terraform-aws-eks-blueprints](https://github.com/aws-ia/terraform-aws-eks-blueprints)
- [Karpenter Best Practices](https://karpenter.sh/)
- [ArgoCD ApplicationSet Patterns](https://argo-cd.readthedocs.io/en/stable/operator-manual/applicationset/)

---

**Built with Terraform | Powered by GitOps | Secured by Design**
