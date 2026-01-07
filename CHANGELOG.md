# Changelog

All notable changes to the Enterprise EKS GitOps Platform project.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added

#### Infrastructure Modules
- Initial project structure with Terraform modules for enterprise-grade EKS deployment
- EKS cluster module with secure defaults:
  - KMS encryption for secrets
  - IRSA (IAM Roles for Service Accounts) enabled
  - Pod Security Standards enforcement
  - Managed node group for critical system pods
  - VPC CNI with network policy support
  - EBS CSI driver integration
- Karpenter autoscaling module with best practices:
  - Multiple NodePool configurations (general-purpose, compute-optimized, memory-optimized)
  - Spot instance interruption handling via SQS and EventBridge
  - Consolidation policies for cost optimization
  - EC2NodeClass configurations with secure defaults (IMDSv2 required)
- Security module with IRSA roles for platform add-ons:
  - AWS Load Balancer Controller
  - External DNS
  - External Secrets Operator
  - Cert Manager
- ArgoCD module with GitOps bootstrap:
  - High-availability configuration (2+ replicas)
  - ApplicationSet pattern implementation
  - Bootstrap Application for GitOps repository sync
  - Prometheus ServiceMonitor integration
#### Comprehensive Documentation
- **GETTING_STARTED.md** - Quick start guide for deployment in under 1 hour
- **PROJECT_SUMMARY.md** - Complete project overview and next steps
- **PROJECT_ARCHITECTURE.md** - Detailed design decisions and architecture
- **docs/DEPLOYMENT.md** - Step-by-step deployment runbook with troubleshooting
- **docs/SECRETS_MANAGEMENT.md** - Complete secrets handling guide including:
  - IRSA (short-term credentials) usage - NO long-lived AWS credentials
  - External Secrets Operator integration
  - Automatic and manual secret rotation procedures
  - Emergency rotation playbooks
  - Compliance and audit trail
- **docs/CI_CD_PIPELINE.md** - Production-ready CI/CD pipeline with:
  - GitHub Actions workflows with OIDC (NO static AWS credentials)
  - Branch strategy (develop → staging → main)
  - Environment gating with manual approvals
  - Security scanning integration
  - Infrastructure and GitOps pipeline examples
- Updated **README.md** with complete usage instructions and references to all documentation
- Example configurations:
  - Production environment example with HA and security hardening
  - Development environment example with cost optimization
- Configuration templates:
  - terraform.tfvars.example with all available options
  - GitOps repository structure guidelines
- Security features:
  - Defense-in-depth architecture (6 layers)
  - No hardcoded credentials (AWS Secrets Manager integration)
  - Network policies and pod security standards
  - IRSA for all AWS service integrations
- Cost optimization features:
  - Karpenter Spot instance support (70% Spot, 30% On-Demand default)
  - Automatic node consolidation and bin-packing
  - Resource limits per NodePool

### Changed
- Removed all emojis and emoticons from documentation files to comply with project code style standards
- Replaced emoji status indicators with text alternatives: [OK], [NO], [DONE], [PASS], etc.
- Updated files: README.md, GETTING_STARTED.md, DOCUMENTATION_AUDIT.md, DOCUMENTATION_CLEANUP_SUMMARY.md, CI_CD_PIPELINE.md, SECRETS_MANAGEMENT.md

### Design Decisions
- **Two-repository pattern**: Separated infrastructure (Terraform) from application manifests (GitOps) for cleaner lifecycle management
- **Hybrid module approach**: Usable both as a root module and as a consumable Terraform module
- **Karpenter over Cluster Autoscaler**: Chosen for faster provisioning and better cost optimization
- **Kyverno over OPA Gatekeeper**: Selected for easier policy authoring and Kubernetes-native integration
- **ApplicationSets over App of Apps**: Implemented for better multi-cluster scalability
- **External Secrets Operator**: Preferred over Secrets Store CSI for more flexible secret management
- **No Crossplane initially**: Deferred to Phase 2 to reduce complexity in POC

### Platform Add-ons Configured
- Karpenter 1.0.6 for intelligent node autoscaling
- Kyverno for policy enforcement (to be implemented in GitOps repo)
- External Secrets Operator for AWS Secrets Manager integration
- AWS Load Balancer Controller for ingress
- External DNS for automatic DNS management
- Cert Manager for TLS certificate automation
- Prometheus for metrics collection
- Grafana for visualization
- Loki for log aggregation

### Security Enhancements

#### NO Long-Lived Credentials Strategy
- **IRSA (IAM Roles for Service Accounts)** for ALL AWS access
  - 1-hour auto-rotating tokens from AWS STS
  - All platform add-ons use IRSA (no Access Keys/Secret Keys)
  - Application pods can use IRSA for AWS service access
- **GitHub Actions OIDC** for CI/CD pipeline (no static credentials)
- **External Secrets Operator** for secret synchronization from AWS Secrets Manager
- Automatic secret rotation support (AWS Secrets Manager)
- Manual rotation procedures documented

#### Infrastructure Security
- KMS encryption for EKS secrets
- IMDSv2 required on all EC2 instances
- Security groups with minimal required access
- No public subnets for worker nodes (NAT Gateway for egress)
- Pod Security Standards enforced at namespace level
- Encrypted Terraform state support (S3 + DynamoDB)
- VPC CNI network policies enabled

## [1.0.0] - TBD

Initial release targeting production-ready POC deployment.

---

## Version History

- **Unreleased** - Initial development (2025-12-14)
  - Core infrastructure modules
  - GitOps bootstrap with ArgoCD
  - Karpenter autoscaling
  - Security hardening
  - Comprehensive documentation

---

## Migration Notes

### From aws-ia/terraform-aws-eks-blueprints

This project is inspired by but differs from aws-ia/terraform-aws-eks-blueprints:

**Similarities:**
- Uses same underlying AWS EKS Terraform module
- Similar VPC structure and networking approach
- IRSA-based security model

**Key Differences:**
- **Karpenter-first**: No Cluster Autoscaler support
- **Kyverno**: Instead of OPA Gatekeeper
- **ApplicationSets**: Modern ArgoCD pattern vs older App of Apps
- **External Secrets Operator**: For secrets management
- **Opinionated**: Fewer configuration options, more secure defaults

---

## Roadmap

See README.md for complete roadmap (Phase 1: POC, Phase 2: Production, Phase 3: Enterprise)
