# EKS GitOps Platform - Deployment Runbook

**Version:** 1.0.0
**Last Updated:** 2025-12-14

---

## Table of Contents

1. [Prerequisites](#prerequisites)
2. [Pre-Deployment Setup](#pre-deployment-setup)
3. [Deployment Steps](#deployment-steps)
4. [Post-Deployment Validation](#post-deployment-validation)
5. [Accessing Services](#accessing-services)
6. [Troubleshooting](#troubleshooting)
7. [Rollback Procedures](#rollback-procedures)

---

## Prerequisites

### Required Tools

Install the following tools before deployment:

```bash
# Terraform
brew install terraform  # macOS
# OR
wget https://releases.hashicorp.com/terraform/1.6.0/terraform_1.6.0_linux_amd64.zip

# AWS CLI
brew install awscli  # macOS
# OR
pip install awscli

# kubectl
brew install kubectl  # macOS
# OR
curl -LO "https://dl.k8s.io/release/$(curl -L -s https://dl.k8s.io/release/stable.txt)/bin/linux/amd64/kubectl"

# helm
brew install helm  # macOS
# OR
curl https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3 | bash
```

### Verify Tool Versions

```bash
terraform version  # Should be >= 1.5
aws --version      # Should be >= 2.0
kubectl version --client
helm version
```

### AWS Credentials

Ensure you have AWS credentials configured:

```bash
aws configure
# OR set environment variables:
export AWS_ACCESS_KEY_ID="YOUR_ACCESS_KEY"
export AWS_SECRET_ACCESS_KEY="YOUR_SECRET_KEY"
export AWS_DEFAULT_REGION="us-west-2"

# Verify access
aws sts get-caller-identity
```

### Required IAM Permissions

Your AWS user/role needs permissions for:
- EKS (full)
- EC2 (VPC, Security Groups, Instances)
- IAM (create roles, policies)
- KMS (create/manage keys)
- CloudWatch Logs
- Secrets Manager
- SQS, EventBridge (for Karpenter)

---

## Pre-Deployment Setup

### 1. Create GitOps Repository

CRITICAL: You must have a GitOps repository before deploying:

```bash
# Create a new repository (example with GitHub)
gh repo create my-org/eks-gitops-config --public --clone

cd eks-gitops-config

# Create the required structure
mkdir -p bootstrap/{applicationsets,projects}
mkdir -p platform-addons/{karpenter,kyverno,external-secrets,aws-load-balancer-controller}
mkdir -p observability/{prometheus,grafana,loki}
mkdir -p applications

# Create a placeholder ApplicationSet
cat > bootstrap/applicationsets/platform-addons.yaml <<EOF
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
      namespace: argocd
    spec:
      project: default
      source:
        repoURL: https://github.com/my-org/eks-gitops-config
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

git add .
git commit -m "Initial GitOps structure"
git push
```

### 2. Create ArgoCD Admin Password Secret

```bash
# Generate a secure password
ARGOCD_PASSWORD=$(openssl rand -base64 32)

# Store in AWS Secrets Manager
aws secretsmanager create-secret \
    --name my-company-prod-argocd-admin \
    --description "ArgoCD admin password for production cluster" \
    --secret-string "{\"password\":\"${ARGOCD_PASSWORD}\"}" \
    --region us-west-2

# Save the ARN for later use
aws secretsmanager describe-secret \
    --secret-id my-company-prod-argocd-admin \
    --region us-west-2 \
    --query 'ARN' \
    --output text
```

### 3. Configure Terraform Backend (Recommended)

```bash
# Create S3 bucket for Terraform state
aws s3 mb s3://my-company-terraform-state --region us-west-2

# Enable versioning
aws s3api put-bucket-versioning \
    --bucket my-company-terraform-state \
    --versioning-configuration Status=Enabled

# Enable encryption
aws s3api put-bucket-encryption \
    --bucket my-company-terraform-state \
    --server-side-encryption-configuration '{
      "Rules": [{
        "ApplyServerSideEncryptionByDefault": {
          "SSEAlgorithm": "AES256"
        }
      }]
    }'

# Create DynamoDB table for state locking
aws dynamodb create-table \
    --table-name terraform-state-lock \
    --attribute-definitions AttributeName=LockID,AttributeType=S \
    --key-schema AttributeName=LockID,KeyType=HASH \
    --billing-mode PAY_PER_REQUEST \
    --region us-west-2
```

Update `versions.tf` to use the backend:

```hcl
backend "s3" {
  bucket         = "my-company-terraform-state"
  key            = "eks/prod/terraform.tfstate"
  region         = "us-west-2"
  encrypt        = true
  dynamodb_table = "terraform-state-lock"
}
```

### 4. Configure Variables

```bash
# Copy the example configuration
cp terraform.tfvars.example terraform.tfvars

# Edit with your values
vim terraform.tfvars
```

**Key values to update:**
- `project_name` - Your project name
- `environment` - dev, staging, or prod
- `gitops_repo_url` - Your GitOps repository URL
- `argocd_admin_password_secret_arn` - ARN from step 2
- `cluster_endpoint_public_access_cidrs` - Restrict to your IP/CIDR
- `external_dns_domain_filters` - Your domains (if using External DNS)

---

## Deployment Steps

### Step 1: Initialize Terraform

```bash
cd /path/to/terraform-aws-eks

terraform init
```

Expected output:
```
Terraform has been successfully initialized!
```

### Step 2: Plan the Deployment

```bash
terraform plan -out=tfplan
```

Review the plan carefully. Expected resources:
- VPC with public/private subnets
- EKS cluster
- Managed node group (system)
- Karpenter infrastructure (IAM roles, SQS queue, EventBridge rules)
- Security IAM roles (IRSA)
- ArgoCD Helm release
- Kubernetes resources (namespaces, manifests)

### Step 3: Apply the Configuration

```bash
# Apply with approval
terraform apply tfplan

# OR apply with auto-approve (use with caution)
terraform apply -auto-approve
```

**Expected Duration:** 15-25 minutes

**Progress indicators:**
- VPC creation: ~2 minutes
- EKS cluster: ~10-15 minutes
- Node group: ~3-5 minutes
- Add-ons (ArgoCD, Karpenter): ~3-5 minutes

### Step 4: Configure kubectl

```bash
# Get the configure command from Terraform output
terraform output -raw configure_kubectl

# OR manually:
aws eks update-kubeconfig \
    --name $(terraform output -raw cluster_name) \
    --region us-west-2
```

### Step 5: Verify Cluster Access

```bash
# Check nodes
kubectl get nodes

# Expected output:
# NAME                         STATUS   ROLES    AGE   VERSION
# ip-10-0-x-x.ec2.internal     Ready    <none>   5m    v1.31.x
# ip-10-0-y-y.ec2.internal     Ready    <none>   5m    v1.31.x
```

---

## Post-Deployment Validation

### 1. Verify Core Components

```bash
# Check all pods are running
kubectl get pods -A

# Expected namespaces and key pods:
# - kube-system: coredns, kube-proxy, vpc-cni, ebs-csi
# - karpenter: karpenter controller
# - argocd: argocd-server, argocd-application-controller, argocd-repo-server
```

### 2. Verify Karpenter

```bash
# Check Karpenter pods
kubectl get pods -n karpenter

# Check NodePools
kubectl get nodepools

# Expected output:
# NAME                NODECLASS
# general-purpose     general-purpose
# compute-optimized   compute-optimized
# memory-optimized    memory-optimized

# Check Karpenter logs
kubectl logs -n karpenter -l app.kubernetes.io/name=karpenter -f
```

### 3. Verify ArgoCD

```bash
# Check ArgoCD pods
kubectl get pods -n argocd

# Check bootstrap Application
kubectl get applications -n argocd

# Expected:
# NAME        SYNC STATUS   HEALTH STATUS
# bootstrap   Synced        Healthy
```

### 4. Verify GitOps Sync

```bash
# Watch ArgoCD sync the GitOps repository
kubectl get applications -n argocd -w

# Check ApplicationSets
kubectl get applicationsets -n argocd
```

### 5. Test Karpenter Provisioning

```bash
# Deploy a test workload
kubectl create deployment inflate --image=public.ecr.aws/eks-distro/kubernetes/pause:3.9 --replicas=0

# Scale up to trigger Karpenter
kubectl scale deployment inflate --replicas=5

# Watch nodes being created
kubectl get nodes -w

# Check Karpenter provisioned nodes
kubectl get nodes -l karpenter.sh/nodepool

# Clean up
kubectl delete deployment inflate
```

---

## Accessing Services

### ArgoCD UI

```bash
# Port forward to ArgoCD server
kubectl port-forward svc/argocd-server -n argocd 8080:443

# In another terminal, get the admin password
kubectl -n argocd get secret argocd-initial-admin-secret \
    -o jsonpath="{.data.password}" | base64 -d

# OR if you configured Secrets Manager:
aws secretsmanager get-secret-value \
    --secret-id $(terraform output -raw argocd_admin_password_secret_arn) \
    --query 'SecretString' \
    --output text | jq -r '.password'

# Access UI at:
# https://localhost:8080
# Username: admin
# Password: (from above command)
```

### Grafana (if deployed via GitOps)

```bash
# Port forward to Grafana
kubectl port-forward svc/grafana -n monitoring 3000:80

# Access at: http://localhost:3000
```

---

## Troubleshooting

### Cluster Creation Fails

**Issue:** Terraform fails during EKS cluster creation

**Solution:**
```bash
# Check IAM permissions
aws eks describe-cluster --name $(terraform output -raw cluster_name)

# Check CloudFormation stack (if exists)
aws cloudformation describe-stacks --region us-west-2

# Check Terraform state
terraform show
```

### Nodes Not Joining Cluster

**Issue:** Managed node group nodes show NotReady

**Solution:**
```bash
# Check node logs
kubectl describe node <node-name>

# Check if nodes can reach API server
kubectl get nodes -o wide

# Verify security group rules
aws ec2 describe-security-groups --group-ids <sg-id>
```

### Karpenter Not Provisioning Nodes

**Issue:** Pods remain pending, no new nodes created

**Solution:**
```bash
# Check Karpenter logs
kubectl logs -n karpenter -l app.kubernetes.io/name=karpenter --tail=100

# Check NodePool configuration
kubectl describe nodepool general-purpose

# Verify IAM role
aws iam get-role --role-name <cluster-name>-karpenter-node

# Check SQS queue
aws sqs get-queue-attributes \
    --queue-url $(terraform output -raw karpenter_queue_url) \
    --attribute-names All
```

### ArgoCD Not Syncing

**Issue:** Bootstrap application fails to sync

**Solution:**
```bash
# Check ArgoCD application status
kubectl describe application bootstrap -n argocd

# Check ArgoCD logs
kubectl logs -n argocd -l app.kubernetes.io/name=argocd-application-controller

# Verify GitOps repository access
kubectl get secret -n argocd argocd-repo-secret

# Force sync
kubectl patch application bootstrap -n argocd \
    --type merge -p '{"spec":{"syncPolicy":{"automated":null}}}'
kubectl patch application bootstrap -n argocd \
    --type merge -p '{"operation":{"initiatedBy":{"username":"admin"},"sync":{}}}'
```

---

## Rollback Procedures

### Rollback Terraform Changes

```bash
# If deployment is in progress, cancel
# Ctrl+C (then may need to clean up partial resources)

# Restore previous state
terraform state pull > current.tfstate.backup
# (restore from backup if you have one)

# OR destroy and redeploy from known-good configuration
terraform destroy -target=module.specific_module
```

### Rollback Cluster Upgrade

```bash
# EKS version cannot be downgraded
# Must restore from backup or recreate cluster

# If you have Velero backups:
velero restore create --from-backup <backup-name>
```

### Emergency Cluster Access

```bash
# If kubectl is not working, use AWS console or CLI
aws eks update-kubeconfig --name <cluster-name> --region us-west-2

# Access via AWS Systems Manager (if enabled)
aws ssm start-session --target <instance-id>
```

---

## Post-Deployment Next Steps

1. **Configure monitoring alerts** - Set up Prometheus AlertManager
2. **Set up backup** - Deploy Velero for cluster backups
3. **Configure SSO** - Enable Dex/OIDC for ArgoCD
4. **Deploy applications** - Add application manifests to GitOps repo
5. **Set up CI/CD** - Configure pipelines to update GitOps repo
6. **Security hardening** - Review and tighten security group rules, RBAC
7. **Cost optimization** - Review Karpenter node usage, enable cluster autoscaler metrics

---

## Support and Resources

- **Project Documentation:** [PROJECT_ARCHITECTURE.md](../../PROJECT_ARCHITECTURE.md)
- **EKS Best Practices:** https://aws.github.io/aws-eks-best-practices/
- **Karpenter Docs:** https://karpenter.sh/
- **ArgoCD Docs:** https://argo-cd.readthedocs.io/
- **Terraform AWS Provider:** https://registry.terraform.io/providers/hashicorp/aws/latest/docs
