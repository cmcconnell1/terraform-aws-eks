# EKS GitOps Platform - Architecture Documentation

**Version:** 1.0.0-POC
**Last Updated:** 2025-12-14
**Status:** Initial Design

---

## Executive Summary

This project provides a production-ready, security-first EKS platform using GitOps principles. Built as a hybrid Terraform module that can be used directly or consumed as a reusable component.

**Key Characteristics:**
- Greenfield implementation with 2025 best practices
- Security-first design with multiple layers of defense
- Scales from POC to production multi-cluster deployments
- Opinionated but customizable

---

## Architecture Overview

### Repository Strategy

**Two-Repository Pattern:**

1. **terraform-aws-eks** (THIS REPO)
   - Infrastructure as Code (Terraform)
   - EKS cluster provisioning
   - VPC, IAM, security configurations
   - Platform add-ons bootstrap
   - Lifecycle: Infrequent, high-impact changes
   - Ownership: Platform/SRE team

2. **eks-gitops-config** (SEPARATE REPO - to be created)
   - ArgoCD Applications and ApplicationSets
   - Helm values and Kustomize overlays
   - Application workload definitions
   - Environment-specific configurations
   - Lifecycle: Frequent application deployments
   - Ownership: Platform team (add-ons) + App teams (workloads)

**Why Two Repos?**
- Clean separation of infrastructure vs application lifecycle
- Different access controls and approval workflows
- ArgoCD watches only GitOps repo (no Terraform state confusion)
- Scales naturally to multi-cluster (one infra repo per cluster, shared GitOps repo)

---

## Technology Stack

### Core Platform

| Component | Technology | Version | Purpose |
|-----------|-----------|---------|---------|
| Container Orchestration | Amazon EKS | 1.31+ | Kubernetes control plane |
| Infrastructure as Code | Terraform | >= 1.5 | Cluster provisioning |
| GitOps Engine | ArgoCD | 2.11+ | Continuous deployment |
| Autoscaling | Karpenter | 0.37+ | Intelligent node provisioning |
| Policy Enforcement | Kyverno | 1.12+ | Security policies, validation |
| Secrets Management | AWS Secrets Manager + External Secrets Operator | Latest | Secret injection |

### Observability Stack

| Component | Purpose | Priority |
|-----------|---------|----------|
| Prometheus | Metrics collection and storage | CRITICAL |
| Grafana | Visualization and dashboards | CRITICAL |
| Loki | Log aggregation | HIGH |
| Tempo | Distributed tracing | FUTURE (post-POC) |

### Security & Networking

- **AWS VPC CNI** (EKS default) with custom networking
- **CoreDNS** for service discovery
- **AWS Load Balancer Controller** for ingress
- **External DNS** for automatic DNS management
- **Cert-Manager** for TLS certificate automation
- **Pod Security Standards** (restricted profile)
- **Network Policies** via VPC CNI network policy engine

---

## Karpenter Architecture

### NodePool Strategy

**Design Philosophy:** Purpose-built node pools for different workload characteristics

```
NodePools:
├── general-purpose (default)
│   ├── Instance Types: t3/t3a, m6i/m6a (2-8 vCPU)
│   ├── Capacity Type: 70% Spot, 30% On-Demand
│   └── Use Case: Stateless apps, web services, APIs
│
├── compute-optimized
│   ├── Instance Types: c6i/c6a/c7i (4-16 vCPU)
│   ├── Capacity Type: 50% Spot, 50% On-Demand
│   └── Use Case: CPU-intensive processing, batch jobs
│
├── memory-optimized
│   ├── Instance Types: r6i/r6a (4-16 vCPU, high memory ratio)
│   ├── Capacity Type: On-Demand only
│   └── Use Case: In-memory caching, data processing
│
├── spot-optimized
│   ├── Instance Types: Wide range (diversified)
│   ├── Capacity Type: 100% Spot
│   └── Use Case: Fault-tolerant batch, CI/CD runners
│
└── system-critical (managed node group fallback)
    ├── Instance Type: t3.medium (2 vCPU, 4GB)
    ├── Capacity: 2-3 nodes, On-Demand
    └── Use Case: ArgoCD, Kyverno, core add-ons
```

**Best Practices Implemented:**
- Consolidation enabled (automatic bin-packing and rightsizing)
- Resource limits per NodePool (prevent runaway scaling)
- Spot diversification across 3+ instance types
- Proper taints and labels for workload isolation
- Pod Disruption Budgets (PDBs) for graceful Spot termination

---

## Security Architecture

### Defense in Depth Layers

**Layer 1: AWS IAM and Network**
- VPC with private subnets for EKS nodes
- Public subnets for load balancers only
- Security groups with minimal required access
- IRSA (IAM Roles for Service Accounts) for pod-level permissions
- No long-lived AWS credentials in cluster

**Layer 2: Kubernetes RBAC**
- Namespace isolation
- Service account per workload
- ClusterRoles and Roles with least privilege
- No default service account token mounting

**Layer 3: Pod Security**
- Pod Security Standards: restricted profile enforced
- Kyverno policies for:
  - Block privileged containers
  - Require read-only root filesystem
  - Drop all capabilities by default
  - Enforce resource limits
  - Disallow host namespaces/ports/paths

**Layer 4: Network Security**
- VPC CNI Network Policies (deny-all default)
- Ingress/egress rules per namespace
- Private API endpoint (with controlled public access for GitOps)

**Layer 5: Secrets Management**
- No secrets in Git (ever)
- AWS Secrets Manager as source of truth
- External Secrets Operator for synchronization
- Encrypted at rest (EKS encryption provider)
- Automatic rotation where supported

**Layer 6: Supply Chain Security**
- Image scanning before deployment
- Kyverno image verification policies
- Allowed registry enforcement
- Signature verification (future: Sigstore/Cosign)

---

## GitOps Flow

### ApplicationSet Pattern

**Structure:**
```
eks-gitops-config/
├── bootstrap/
│   └── root-application.yaml          # App of Apps root
├── applicationsets/
│   ├── platform-addons.yaml           # Core infrastructure add-ons
│   ├── observability.yaml             # Monitoring stack
│   └── applications.yaml              # User workloads
├── platform-addons/
│   ├── base/                          # Base manifests
│   └── overlays/                      # Environment-specific
│       ├── dev/
│       ├── staging/
│       └── prod/
├── observability/
│   ├── prometheus/
│   ├── grafana/
│   └── loki/
└── applications/
    └── [team-specific-apps]/
```

**Deployment Flow:**

1. **Cluster Creation** (this repo):
   ```
   terraform apply
   → EKS cluster created
   → Karpenter installed
   → ArgoCD installed
   → Bootstrap Application created (points to GitOps repo)
   ```

2. **ArgoCD Bootstrap** (automated):
   ```
   ArgoCD applies bootstrap/root-application.yaml
   → Reads applicationsets/platform-addons.yaml
   → Deploys all platform add-ons
   → Self-healing and auto-sync enabled
   ```

3. **Day 2 Operations** (GitOps only):
   ```
   Developer commits to eks-gitops-config
   → ArgoCD detects change
   → Validates with Kyverno policies
   → Syncs to cluster
   → Prometheus alerts on anomalies
   ```

---

## Deployment Workflow

### Initial Deployment (POC)

```bash
# 1. Clone this repo and configure
git clone <this-repo>
cd terraform-aws-eks
cp examples/production/terraform.tfvars.example terraform.tfvars
# Edit terraform.tfvars with your values

# 2. Deploy infrastructure
terraform init
terraform plan
terraform apply

# 3. Configure kubectl
aws eks update-kubeconfig --name <cluster-name> --region <region>

# 4. Verify core components
kubectl get nodes                    # Karpenter-managed nodes
kubectl get pods -n argocd          # ArgoCD running
kubectl get pods -n kyverno         # Kyverno running

# 5. Access ArgoCD UI
kubectl port-forward svc/argocd-server -n argocd 8080:443
# Login with admin credentials from AWS Secrets Manager

# 6. Bootstrap GitOps (automated via Terraform)
# ArgoCD automatically syncs from eks-gitops-config repo
```

### Day 2 Operations

**All changes via Git:**
- Add application: Create ApplicationSet in GitOps repo
- Update configuration: Modify Helm values in GitOps repo
- Upgrade add-ons: Update version in ApplicationSet
- Scale workloads: HPA + Karpenter handle automatically

**Terraform only for:**
- EKS version upgrades
- VPC changes
- IAM role modifications
- Adding/removing managed node groups

---

## Cost Optimization

**Expected Savings (vs all On-Demand):**
- Karpenter consolidation: 30-40% reduction
- Spot usage (70%): 60-70% savings on spot nodes
- Right-sizing: 15-25% from automatic instance selection
- **Total estimated savings: 50-60%** (conservative)

**Cost Monitoring:**
- Kubecost (optional, recommended for prod)
- AWS Cost Explorer tags
- Prometheus metrics for resource usage

---

## Scaling Path

**POC → Production Maturity:**

| Capability | POC (Phase 1) | Production (Phase 2) | Enterprise (Phase 3) |
|------------|---------------|----------------------|----------------------|
| Clusters | Single dev cluster | Dev + Staging + Prod | Multi-region, multi-account |
| GitOps | Single ApplicationSet | Environment-specific | Multi-cluster ApplicationSets |
| Observability | Prometheus + Grafana + Loki | + Tempo, AlertManager | + Thanos, long-term storage |
| Security | Kyverno baseline | + OPA, admission webhooks | + Falco, runtime security |
| DR/HA | Single AZ | Multi-AZ | Multi-region active-active |
| Secrets | Secrets Manager | + Rotation policies | + HSM, external KMS |
| Crossplane | Not implemented | Evaluate | Multi-cloud abstractions |

---

## Design Decisions & Rationale

### Why Karpenter over Cluster Autoscaler?
- Faster provisioning (seconds vs minutes)
- More flexible instance selection
- Better bin-packing and consolidation
- Future-proof (AWS-recommended path)

### Why Kyverno over OPA Gatekeeper?
- Easier to write policies (no Rego learning curve)
- Better Kubernetes-native integration
- Mutation + validation in one tool
- Growing community adoption

### Why ApplicationSets over App of Apps?
- Scales to multi-cluster naturally
- Template-based (DRY principle)
- Better for environment promotion
- Matrix and list generators for flexibility

### Why External Secrets Operator over Secrets Store CSI?
- More flexible sync strategies
- Better secret rotation support
- Works with any secret manager
- GitOps-friendly (CRD-based)

### Why not Crossplane initially?
- Adds significant complexity
- Not needed if Terraform manages infra
- Evaluate after core platform is stable
- Can add later for self-service use cases

---

## Success Metrics

**POC Success Criteria:**
- [ ] EKS cluster deploys successfully with Terraform
- [ ] Karpenter provisions nodes within 60 seconds of pod pending
- [ ] ArgoCD syncs all platform add-ons from GitOps repo
- [ ] Kyverno blocks non-compliant pod (test: privileged container)
- [ ] Secrets injected from AWS Secrets Manager via External Secrets
- [ ] Prometheus collecting metrics, Grafana dashboards accessible
- [ ] Loki aggregating logs from all pods
- [ ] Sample application deploys via ApplicationSet
- [ ] Spot termination handled gracefully (simulate)
- [ ] Documentation complete and runbook tested

**Production Readiness (Phase 2):**
- [ ] Multi-environment deployment (dev/staging/prod)
- [ ] Backup and restore tested (Velero)
- [ ] Disaster recovery runbook validated
- [ ] Security audit passed
- [ ] Load testing completed
- [ ] Monitoring and alerting configured
- [ ] On-call runbooks created

---

## Next Steps

1. **Immediate (This Session):**
   - Create Terraform module structure
   - Implement base EKS configuration
   - Configure Karpenter NodePools
   - Set up ArgoCD bootstrap

2. **Phase 1 (POC - 1-2 weeks):**
   - Complete all platform add-ons
   - Create GitOps repository structure
   - Implement baseline Kyverno policies
   - Deploy observability stack
   - Write deployment runbook

3. **Phase 2 (Production Hardening - 2-4 weeks):**
   - Multi-environment deployment
   - Enhanced security controls
   - Backup/restore implementation
   - Performance testing and tuning

4. **Phase 3 (Enterprise Scale - ongoing):**
   - Multi-cluster deployment
   - Advanced observability (Tempo, Thanos)
   - Evaluate Crossplane
   - Self-service developer platform

---

## References

- [AWS EKS Best Practices Guide](https://aws.github.io/aws-eks-best-practices/)
- [Karpenter Documentation](https://karpenter.sh/)
- [ArgoCD Documentation](https://argo-cd.readthedocs.io/)
- [Kyverno Policy Library](https://kyverno.io/policies/)
- [EKS Blueprints](https://github.com/aws-ia/terraform-aws-eks-blueprints)
- [External Secrets Operator](https://external-secrets.io/)
