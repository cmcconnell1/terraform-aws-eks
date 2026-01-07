# Getting Started - Quick Reference

**Fast track to deploying your EKS platform in under 1 hour**

---

## Prerequisites Checklist

Before you begin, ensure you have:

- [ ] AWS account with admin permissions (or required IAM permissions)
- [ ] Terraform >= 1.5 installed
- [ ] AWS CLI configured
- [ ] kubectl installed
- [ ] helm installed
- [ ] Git repository for GitOps manifests (or ready to create one)

---

## Quick Start (6 Steps)

### Step 1: Configure AWS Backend (5 minutes)

```bash
# Create S3 bucket for Terraform state
export PROJECT_NAME="mycompany"
export ENV="dev"
export AWS_REGION="us-west-2"
export AWS_ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)

aws s3 mb s3://${PROJECT_NAME}-terraform-state --region ${AWS_REGION}
aws s3api put-bucket-versioning \
    --bucket ${PROJECT_NAME}-terraform-state \
    --versioning-configuration Status=Enabled

# Create DynamoDB table for state locking
aws dynamodb create-table \
    --table-name terraform-state-lock \
    --attribute-definitions AttributeName=LockID,AttributeType=S \
    --key-schema AttributeName=LockID,KeyType=HASH \
    --billing-mode PAY_PER_REQUEST \
    --region ${AWS_REGION}
```

Edit `versions.tf` and uncomment backend configuration:
```hcl
terraform {
  backend "s3" {
    bucket         = "mycompany-terraform-state"
    key            = "eks/dev/terraform.tfstate"
    region         = "us-west-2"
    encrypt        = true
    dynamodb_table = "terraform-state-lock"
  }
}
```

### Step 2: Create GitOps Repository (10 minutes)

```bash
# Create new repository
gh repo create ${PROJECT_NAME}/eks-gitops-config --public --clone
cd eks-gitops-config

# Create structure
mkdir -p bootstrap/applicationsets
mkdir -p platform-addons/{karpenter,kyverno,external-secrets,aws-load-balancer-controller,external-dns,cert-manager}
mkdir -p observability/{prometheus,grafana,loki}
mkdir -p applications

# Create bootstrap ApplicationSet
cat > bootstrap/applicationsets/platform-addons.yaml <<'EOF'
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
          - name: external-secrets
            namespace: external-secrets
  template:
    metadata:
      name: '{{name}}'
      namespace: argocd
    spec:
      project: default
      source:
        repoURL: https://github.com/YOUR_ORG/eks-gitops-config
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
EOF

# Create placeholder for each add-on (minimal Helm values)
for addon in karpenter kyverno external-secrets aws-load-balancer-controller external-dns cert-manager; do
  cat > platform-addons/${addon}/values.yaml <<EOF
# Placeholder - will be populated by ArgoCD
# Add Helm values here
EOF
done

# Commit and push
git add .
git commit -m "Initial GitOps repository structure"
git push

# Note the repository URL
echo "GitOps repo URL: https://github.com/${PROJECT_NAME}/eks-gitops-config"
cd ..
```

### Step 3: Create Secrets (5 minutes)

```bash
# Generate ArgoCD admin password
ARGOCD_PASSWORD=$(openssl rand -base64 32)

# Store in AWS Secrets Manager
aws secretsmanager create-secret \
    --name ${PROJECT_NAME}-${ENV}-argocd-admin \
    --description "ArgoCD admin password for ${ENV} environment" \
    --secret-string "{\"password\":\"${ARGOCD_PASSWORD}\"}" \
    --region ${AWS_REGION}

# Get the ARN
ARGOCD_SECRET_ARN=$(aws secretsmanager describe-secret \
    --secret-id ${PROJECT_NAME}-${ENV}-argocd-admin \
    --region ${AWS_REGION} \
    --query 'ARN' \
    --output text)

echo "ArgoCD Secret ARN: ${ARGOCD_SECRET_ARN}"
echo "ArgoCD Password: ${ARGOCD_PASSWORD}"  # Save this securely
```

### Step 4: Configure Terraform (5 minutes)

```bash
cd terraform-aws-eks

# Copy example configuration
cp terraform.tfvars.example terraform.tfvars

# Edit terraform.tfvars
# Replace these values:
#   - project_name = "mycompany"
#   - gitops_repo_url = "https://github.com/mycompany/eks-gitops-config"
#   - argocd_admin_password_secret_arn = "<ARN_FROM_STEP_3>"

# Quick edit (or use your favorite editor)
cat > terraform.tfvars <<EOF
project_name = "${PROJECT_NAME}"
environment  = "${ENV}"
aws_region   = "${AWS_REGION}"

vpc_cidr           = "10.0.0.0/16"
availability_zones = ["${AWS_REGION}a", "${AWS_REGION}b", "${AWS_REGION}c"]

kubernetes_version = "1.31"

# GitOps configuration
gitops_repo_url      = "https://github.com/${PROJECT_NAME}/eks-gitops-config"
gitops_repo_revision = "main"
gitops_repo_path     = "bootstrap"

# ArgoCD
argocd_admin_password_secret_arn = "${ARGOCD_SECRET_ARN}"

# Platform configuration (all enabled)
enable_karpenter  = true
enable_kyverno    = true
enable_prometheus = true
enable_grafana    = true
enable_loki       = true

enable_external_secrets         = true
enable_aws_load_balancer_controller = true
enable_external_dns             = false  # Set to true if you have Route53 zones
enable_cert_manager             = false  # Set to true if you need TLS certs

tags = {
  Owner       = "Platform Team"
  Environment = "${ENV}"
}
EOF
```

### Step 5: Deploy Infrastructure (15-25 minutes)

```bash
# Initialize Terraform
terraform init

# Review the plan
terraform plan

# Deploy (this takes 15-25 minutes)
terraform apply

# Configure kubectl
aws eks update-kubeconfig \
    --name $(terraform output -raw cluster_name) \
    --region ${AWS_REGION}

# Verify cluster access
kubectl get nodes
```

### Step 6: Verify Deployment (5 minutes)

```bash
# Check all pods are running
kubectl get pods -A

# Verify ArgoCD
kubectl get pods -n argocd
kubectl get applications -n argocd

# Verify Karpenter
kubectl get nodepools
kubectl get pods -n karpenter

# Access ArgoCD UI
kubectl port-forward svc/argocd-server -n argocd 8080:443 &

# Get admin password
echo "ArgoCD URL: https://localhost:8080"
echo "Username: admin"
echo "Password: ${ARGOCD_PASSWORD}"  # From Step 3

# Open browser
open https://localhost:8080
```

---

## What Just Happened?

1. [DONE] **Created AWS backend** for Terraform state
2. [DONE] **Created GitOps repository** with bootstrap ApplicationSet
3. [DONE] **Stored secrets securely** in AWS Secrets Manager
4. [DONE] **Deployed EKS cluster** with:
   - Secure defaults (KMS encryption, Pod Security Standards)
   - Karpenter for autoscaling
   - ArgoCD for GitOps
   - IRSA roles for all add-ons
5. [DONE] **Bootstrapped GitOps** - ArgoCD is watching your GitOps repo
6. [DONE] **Verified** everything is running

---

## Next Steps

### Immediate (Next 30 minutes)

1. **Populate GitOps Repository** with actual Helm values:
   ```bash
   cd eks-gitops-config

   # Example: Add Karpenter Helm values
   cat > platform-addons/karpenter/values.yaml <<EOF
   # Karpenter configuration will be here
   # ArgoCD will deploy this
   EOF

   git add .
   git commit -m "Add Karpenter configuration"
   git push

   # Watch ArgoCD sync
   kubectl get applications -n argocd -w
   ```

2. **Add Kyverno Policies**:
   - See [SECURITY.md](./SECURITY.md) for baseline policies
   - Add to `platform-addons/kyverno/`

3. **Configure Observability**:
   - Add Prometheus scrape configs
   - Import Grafana dashboards
   - Configure Loki for log aggregation

### Short-term (Next Week)

4. **Deploy a Test Application**:
   ```bash
   cd eks-gitops-config
   mkdir -p applications/demo-app

   # Add application manifests
   # Commit and push
   # Watch ArgoCD deploy
   ```

5. **Test Karpenter Autoscaling**:
   ```bash
   kubectl create deployment inflate --image=nginx --replicas=0
   kubectl scale deployment inflate --replicas=10
   kubectl get nodes -w  # Watch Karpenter provision nodes
   ```

6. **Configure External Secrets**:
   - Create secrets in AWS Secrets Manager
   - Create ExternalSecret CRDs in GitOps repo
   - See [SECRETS_MANAGEMENT.md](./SECRETS_MANAGEMENT.md)

7. **Set up CI/CD Pipeline**:
   - See [CI_CD_PIPELINE.md](./CI_CD_PIPELINE.md)
   - Configure GitHub Actions with OIDC
   - Implement branch protection and gating

### Medium-term (Next Month)

8. **Add Backup Solution** (Velero)
9. **Configure Monitoring Alerts** (AlertManager)
10. **Implement Network Policies**
11. **Add SSL/TLS** (if using cert-manager)
12. **Deploy Staging Environment**

---

## Common Issues

### Issue: Terraform apply fails with "cluster already exists"

**Solution:**
```bash
# If you're re-running, destroy first
terraform destroy
# Then try again
terraform apply
```

### Issue: kubectl can't connect to cluster

**Solution:**
```bash
# Update kubeconfig
aws eks update-kubeconfig \
    --name YOUR_CLUSTER_NAME \
    --region us-west-2

# Verify
kubectl config current-context
```

### Issue: ArgoCD bootstrap application not syncing

**Solution:**
```bash
# Check ArgoCD logs
kubectl logs -n argocd -l app.kubernetes.io/name=argocd-application-controller

# Verify GitOps repo is accessible
kubectl exec -n argocd -it deploy/argocd-server -- \
    argocd repo list

# Force sync
kubectl patch application bootstrap -n argocd \
    --type merge -p '{"operation":{"sync":{}}}'
```

### Issue: Karpenter not provisioning nodes

**Solution:**
```bash
# Check Karpenter logs
kubectl logs -n karpenter -l app.kubernetes.io/name=karpenter

# Verify NodePools exist
kubectl get nodepools

# Check for pending pods
kubectl get pods -A | grep Pending
```

---

## Cost Estimate

For this quick start configuration (development):

| Component | Cost/month |
|-----------|------------|
| EKS Control Plane | $73 |
| System Nodes (2x t3.medium) | ~$60 |
| Karpenter Nodes (varies) | ~$50-150 |
| NAT Gateway (3 AZs) | ~$100 |
| Data Transfer | ~$20 |
| **Total** | **~$300-400/month** |

**Optimization tips:**
- Use single NAT gateway for dev (edit VPC module)
- Use 2 AZs instead of 3 for dev
- Enable Karpenter consolidation (already configured)
- Use Spot instances (already 70% Spot)

---

## Security Checklist

Before going to production, ensure:

- [ ] Restrict `cluster_endpoint_public_access_cidrs` to your IP/VPN
- [ ] Enable CloudTrail logging
- [ ] Review IAM policies for least privilege
- [ ] Enable AWS Config for compliance
- [ ] Set up backup solution (Velero)
- [ ] Configure monitoring alerts
- [ ] Implement network policies
- [ ] Review and enforce Kyverno policies
- [ ] Rotate secrets regularly
- [ ] Enable pod security standards in production
- [ ] Set up incident response procedures

See [SECRETS_MANAGEMENT.md](./SECRETS_MANAGEMENT.md) for detailed security guidance.

---

## Documentation Reference

| Topic | Document |
|-------|----------|
| **Architecture** | [PROJECT_ARCHITECTURE.md](./PROJECT_ARCHITECTURE.md) |
| **Deployment** | [docs/runbooks/DEPLOYMENT.md](./docs/runbooks/DEPLOYMENT.md) |
| **Secrets & Rotation** | [SECRETS_MANAGEMENT.md](./SECRETS_MANAGEMENT.md) |
| **CI/CD Pipeline** | [CI_CD_PIPELINE.md](./CI_CD_PIPELINE.md) |
| **Project Summary** | [PROJECT_SUMMARY.md](./PROJECT_SUMMARY.md) |

---

## Support

- **Issues**: Check [PROJECT_SUMMARY.md](./PROJECT_SUMMARY.md) for common issues
- **Questions**: Review architecture documentation
- **Best Practices**: See AWS EKS best practices guide

---

**You're Ready!** You now have a production-ready EKS platform with GitOps. Start deploying applications and customizing to your needs.
