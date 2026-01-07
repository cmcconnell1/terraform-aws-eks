# CI/CD Pipeline & Branch Strategy

**Last Updated:** 2025-12-14

This document describes the CI/CD pipeline for deploying infrastructure and managing the GitOps workflow with proper environment gating.

---

## Branch Strategy

```
main (production)
  ↑
  │ PR + Approvals + Tests
  │
staging
  ↑
  │ PR + Tests
  │
develop (development)
  ↑
  │ Direct commits allowed (dev team)
  │
feature/* branches
```

### Branch Protection Rules

| Branch | Direct Commits | PR Required | Approvals | Status Checks | Deployed To |
|--------|---------------|-------------|-----------|---------------|-------------|
| `main` | [NO] Blocked | [YES] Required | 2+ reviewers | All passing | Production |
| `staging` | [NO] Blocked | [YES] Required | 1+ reviewer | All passing | Staging |
| `develop` | [YES] Allowed | [OPTIONAL] | 0 | All passing | Development |
| `feature/*` | [YES] Allowed | - | - | - | Ephemeral (optional) |

### Workflow

1. **Feature Development**: Developer creates `feature/my-feature` branch
2. **Dev Deployment**: Merge to `develop` → Auto-deploy to dev environment
3. **Staging Promotion**: PR from `develop` to `staging` → Review → Deploy to staging
4. **Production Promotion**: PR from `staging` to `main` → 2+ approvals → Deploy to prod

---

## Repository Structure

### Infrastructure Repository (This Repo)

```
terraform-aws-eks/
├── .github/
│   └── workflows/
│       ├── terraform-plan.yml       # Plan on PR
│       ├── terraform-apply-dev.yml  # Auto-apply develop
│       ├── terraform-apply-stg.yml  # Apply staging (manual approval)
│       └── terraform-apply-prod.yml # Apply production (manual approval)
├── environments/
│   ├── dev/
│   │   ├── terraform.tfvars
│   │   └── backend.tf
│   ├── staging/
│   │   ├── terraform.tfvars
│   │   └── backend.tf
│   └── production/
│       ├── terraform.tfvars
│       └── backend.tf
└── modules/  # Shared modules
```

### GitOps Repository

```
eks-gitops-config/
├── .github/
│   └── workflows/
│       ├── lint-manifests.yml       # Validate YAML on PR
│       └── sync-preview.yml         # Preview changes
├── environments/
│   ├── dev/
│   ├── staging/
│   └── production/
└── base/  # Shared manifests
```

---

## Infrastructure Pipeline (Terraform)

### GitHub Actions with OIDC (No Long-Lived Credentials)

**Setup AWS OIDC Provider:**
```bash
# Create OIDC provider (one-time setup)
aws iam create-open-id-connect-provider \
    --url "https://token.actions.githubusercontent.com" \
    --client-id-list "sts.amazonaws.com" \
    --thumbprint-list "6938fd4d98bab03faadb97b34396831e3780aea1"

# Create IAM role for GitHub Actions
cat > trust-policy.json <<EOF
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Principal": {
        "Federated": "arn:aws:iam::ACCOUNT_ID:oidc-provider/token.actions.githubusercontent.com"
      },
      "Action": "sts:AssumeRoleWithWebIdentity",
      "Condition": {
        "StringEquals": {
          "token.actions.githubusercontent.com:aud": "sts.amazonaws.com"
        },
        "StringLike": {
          "token.actions.githubusercontent.com:sub": "repo:YOUR_ORG/terraform-aws-eks:*"
        }
      }
    }
  ]
}
EOF

aws iam create-role \
    --role-name GitHubActions-Terraform-Dev \
    --assume-role-policy-document file://trust-policy.json

# Attach policies
aws iam attach-role-policy \
    --role-name GitHubActions-Terraform-Dev \
    --policy-arn arn:aws:iam::aws:policy/PowerUserAccess
```

**Create separate roles for each environment:**
- `GitHubActions-Terraform-Dev` (PowerUser - auto-apply)
- `GitHubActions-Terraform-Staging` (PowerUser - manual approval)
- `GitHubActions-Terraform-Prod` (PowerUser - manual approval + restricted)

### Terraform Plan Workflow

`.github/workflows/terraform-plan.yml`:
```yaml
name: Terraform Plan

on:
  pull_request:
    branches: [develop, staging, main]
    paths:
      - '**.tf'
      - 'environments/**'
      - '.github/workflows/terraform-*.yml'

permissions:
  id-token: write
  contents: read
  pull-requests: write

jobs:
  plan:
    name: Plan ${{ matrix.environment }}
    runs-on: ubuntu-latest
    strategy:
      matrix:
        environment:
          - dev
          - staging
          - production

    steps:
      - name: Checkout
        uses: actions/checkout@v4

      - name: Configure AWS Credentials
        uses: aws-actions/configure-aws-credentials@v4
        with:
          role-to-assume: arn:aws:iam::${{ secrets.AWS_ACCOUNT_ID }}:role/GitHubActions-Terraform-${{ matrix.environment == 'dev' && 'Dev' || matrix.environment == 'staging' && 'Staging' || 'Prod' }}
          aws-region: us-west-2
          role-session-name: GitHubActions-Terraform-Plan

      - name: Setup Terraform
        uses: hashicorp/setup-terraform@v3
        with:
          terraform_version: 1.6.0

      - name: Terraform Init
        working-directory: ./environments/${{ matrix.environment }}
        run: terraform init

      - name: Terraform Validate
        working-directory: ./environments/${{ matrix.environment }}
        run: terraform validate

      - name: Terraform Format Check
        working-directory: ./environments/${{ matrix.environment }}
        run: terraform fmt -check -recursive

      - name: Terraform Plan
        id: plan
        working-directory: ./environments/${{ matrix.environment }}
        run: |
          terraform plan -no-color -out=tfplan
          terraform show -no-color tfplan > plan.txt

      - name: Comment Plan on PR
        uses: actions/github-script@v7
        with:
          script: |
            const fs = require('fs');
            const plan = fs.readFileSync('./environments/${{ matrix.environment }}/plan.txt', 'utf8');
            const truncatedPlan = plan.length > 65000 ? plan.substring(0, 65000) + '\n\n...Plan truncated...' : plan;

            github.rest.issues.createComment({
              issue_number: context.issue.number,
              owner: context.repo.owner,
              repo: context.repo.repo,
              body: `## Terraform Plan - ${{ matrix.environment }}\n\`\`\`hcl\n${truncatedPlan}\n\`\`\``
            });

      - name: Run Security Scan (tfsec)
        uses: aquasecurity/tfsec-action@v1.0.0
        with:
          working_directory: ./environments/${{ matrix.environment }}
          soft_fail: false

      - name: Run Cost Estimation (Infracost)
        uses: infracost/actions/setup@v2
        with:
          api-key: ${{ secrets.INFRACOST_API_KEY }}

      - name: Generate Cost Estimate
        run: |
          cd ./environments/${{ matrix.environment }}
          infracost breakdown --path=. --format=json --out-file=/tmp/infracost.json
          infracost comment github --path=/tmp/infracost.json \
            --repo=${{ github.repository }} \
            --pull-request=${{ github.event.pull_request.number }} \
            --github-token=${{ secrets.GITHUB_TOKEN }}
```

### Terraform Apply Workflows

#### Development (Auto-Apply)

`.github/workflows/terraform-apply-dev.yml`:
```yaml
name: Deploy to Development

on:
  push:
    branches: [develop]
    paths:
      - '**.tf'
      - 'environments/dev/**'

permissions:
  id-token: write
  contents: read

jobs:
  deploy:
    name: Apply to Dev
    runs-on: ubuntu-latest
    environment: development

    steps:
      - name: Checkout
        uses: actions/checkout@v4

      - name: Configure AWS Credentials
        uses: aws-actions/configure-aws-credentials@v4
        with:
          role-to-assume: arn:aws:iam::${{ secrets.AWS_ACCOUNT_ID }}:role/GitHubActions-Terraform-Dev
          aws-region: us-west-2

      - name: Setup Terraform
        uses: hashicorp/setup-terraform@v3

      - name: Terraform Init
        working-directory: ./environments/dev
        run: terraform init

      - name: Terraform Apply
        working-directory: ./environments/dev
        run: terraform apply -auto-approve

      - name: Update Cluster Config
        run: |
          aws eks update-kubeconfig --name $(terraform output -raw cluster_name) --region us-west-2
        working-directory: ./environments/dev

      - name: Verify Deployment
        run: |
          kubectl get nodes
          kubectl get pods -A
          kubectl get applications -n argocd
```

#### Staging (Manual Approval)

`.github/workflows/terraform-apply-staging.yml`:
```yaml
name: Deploy to Staging

on:
  push:
    branches: [staging]
    paths:
      - '**.tf'
      - 'environments/staging/**'

permissions:
  id-token: write
  contents: read

jobs:
  deploy:
    name: Apply to Staging
    runs-on: ubuntu-latest
    environment:
      name: staging
      url: https://argocd-staging.example.com

    steps:
      - name: Checkout
        uses: actions/checkout@v4

      - name: Configure AWS Credentials
        uses: aws-actions/configure-aws-credentials@v4
        with:
          role-to-assume: arn:aws:iam::${{ secrets.AWS_ACCOUNT_ID }}:role/GitHubActions-Terraform-Staging
          aws-region: us-west-2

      - name: Setup Terraform
        uses: hashicorp/setup-terraform@v3

      - name: Terraform Init
        working-directory: ./environments/staging
        run: terraform init

      - name: Terraform Plan
        working-directory: ./environments/staging
        run: terraform plan -out=tfplan

      - name: Terraform Apply
        working-directory: ./environments/staging
        run: terraform apply tfplan

      - name: Run Smoke Tests
        run: |
          aws eks update-kubeconfig --name $(terraform output -raw cluster_name) --region us-west-2
          kubectl wait --for=condition=ready pod -l app.kubernetes.io/name=argocd-server -n argocd --timeout=300s
          kubectl get applications -n argocd
        working-directory: ./environments/staging

      - name: Notify Slack
        uses: slackapi/slack-github-action@v1.24.0
        with:
          webhook-url: ${{ secrets.SLACK_WEBHOOK_STAGING }}
          payload: |
            {
              "text": "Staging deployment completed for ${{ github.repository }}",
              "blocks": [
                {
                  "type": "section",
                  "text": {
                    "type": "mrkdwn",
                    "text": ":white_check_mark: Staging deployment completed\n*Repository:* ${{ github.repository }}\n*Commit:* ${{ github.sha }}\n*Author:* ${{ github.actor }}"
                  }
                }
              ]
            }
```

#### Production (Manual Approval + Additional Gates)

`.github/workflows/terraform-apply-prod.yml`:
```yaml
name: Deploy to Production

on:
  push:
    branches: [main]
    paths:
      - '**.tf'
      - 'environments/production/**'

permissions:
  id-token: write
  contents: read
  issues: write

jobs:
  security-scan:
    name: Security Scan
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4

      - name: Run Checkov
        uses: bridgecrewio/checkov-action@master
        with:
          directory: ./environments/production
          framework: terraform
          soft_fail: false

  deploy:
    name: Apply to Production
    needs: [security-scan]
    runs-on: ubuntu-latest
    environment:
      name: production
      url: https://argocd.example.com

    steps:
      - name: Checkout
        uses: actions/checkout@v4

      - name: Configure AWS Credentials
        uses: aws-actions/configure-aws-credentials@v4
        with:
          role-to-assume: arn:aws:iam::${{ secrets.AWS_ACCOUNT_ID }}:role/GitHubActions-Terraform-Prod
          aws-region: us-west-2

      - name: Setup Terraform
        uses: hashicorp/setup-terraform@v3

      - name: Terraform Init
        working-directory: ./environments/production
        run: terraform init

      - name: Terraform Plan
        working-directory: ./environments/production
        run: terraform plan -out=tfplan

      - name: Wait for Manual Approval
        uses: trstringer/manual-approval@v1
        with:
          secret: ${{ secrets.GITHUB_TOKEN }}
          approvers: platform-team,devops-leads
          minimum-approvals: 2
          issue-title: "Production Deployment Approval Required"

      - name: Terraform Apply
        working-directory: ./environments/production
        run: terraform apply tfplan

      - name: Smoke Tests
        run: |
          aws eks update-kubeconfig --name $(terraform output -raw cluster_name) --region us-west-2

          # Verify critical components
          kubectl wait --for=condition=ready pod -l app.kubernetes.io/name=argocd-server -n argocd --timeout=300s
          kubectl wait --for=condition=ready pod -l app.kubernetes.io/name=karpenter -n karpenter --timeout=300s

          # Check all applications are healthy
          kubectl get applications -n argocd -o json | jq -e '.items[] | select(.status.health.status != "Healthy") | .metadata.name' && exit 1 || echo "All apps healthy"
        working-directory: ./environments/production

      - name: Create Deployment Record
        uses: actions/github-script@v7
        with:
          script: |
            await github.rest.issues.create({
              owner: context.repo.owner,
              repo: context.repo.repo,
              title: `Production Deployment - ${new Date().toISOString()}`,
              body: `Production deployment completed successfully.\n\n**Commit:** ${context.sha}\n**Author:** ${context.actor}\n**Workflow:** ${context.workflow}`,
              labels: ['deployment', 'production']
            });

      - name: Notify Slack
        uses: slackapi/slack-github-action@v1.24.0
        with:
          webhook-url: ${{ secrets.SLACK_WEBHOOK_PROD }}
          payload: |
            {
              "text": ":rocket: Production deployment completed",
              "blocks": [
                {
                  "type": "section",
                  "text": {
                    "type": "mrkdwn",
                    "text": ":rocket: *Production deployment completed*\n*Repository:* ${{ github.repository }}\n*Commit:* ${{ github.sha }}\n*Author:* ${{ github.actor }}"
                  }
                },
                {
                  "type": "context",
                  "elements": [
                    {
                      "type": "mrkdwn",
                      "text": "<${{ github.server_url }}/${{ github.repository }}/actions/runs/${{ github.run_id }}|View workflow run>"
                    }
                  ]
                }
              ]
            }
```

---

## GitOps Repository Pipeline

### Manifest Validation

`.github/workflows/lint-manifests.yml`:
```yaml
name: Validate Manifests

on:
  pull_request:
    paths:
      - '**.yaml'
      - '**.yml'

jobs:
  validate:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4

      - name: YAML Lint
        uses: ibiqlik/action-yamllint@v3
        with:
          config_file: .yamllint.yml

      - name: Validate Kubernetes Manifests
        uses: instrumenta/kubeval-action@master
        with:
          files: |
            platform-addons/
            observability/
            applications/

      - name: Kyverno Policy Test
        uses: kyverno/action-policies@v1
        with:
          policies: policies/
          resources: test-resources/

      - name: OPA Conftest
        uses: instrumenta/conftest-action@master
        with:
          files: platform-addons/ observability/
          policy: policy/
```

### ArgoCD Sync Preview

`.github/workflows/sync-preview.yml`:
```yaml
name: ArgoCD Sync Preview

on:
  pull_request:
    branches: [develop, staging, main]

jobs:
  preview:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4

      - name: ArgoCD Diff
        uses: clowdhaus/argocd-diff-preview@v1
        with:
          argocd-server: ${{ secrets.ARGOCD_SERVER }}
          argocd-token: ${{ secrets.ARGOCD_TOKEN }}
          github-token: ${{ secrets.GITHUB_TOKEN }}
```

---

## Environment Configuration

### Development Environment

**Auto-deployed on merge to `develop`:**
- Fast feedback loop
- Developers can test changes quickly
- Non-critical, can tolerate brief downtime

**Configuration:**
```hcl
# environments/dev/terraform.tfvars
project_name = "acme"
environment  = "dev"

# Cost-optimized settings
system_node_group = {
  instance_types = ["t3.medium"]
  min_size       = 2
  max_size       = 3
}

# More permissive for development
cluster_endpoint_public_access_cidrs = ["0.0.0.0/0"]
enable_pod_security_standards        = false
```

### Staging Environment

**Manual approval required:**
- Production-like configuration
- Used for integration testing
- Pre-production validation

**Configuration:**
```hcl
# environments/staging/terraform.tfvars
project_name = "acme"
environment  = "staging"

# Production-like settings
system_node_group = {
  instance_types = ["t3.large"]
  min_size       = 3
  max_size       = 5
}

# Restricted access
cluster_endpoint_public_access_cidrs = ["10.0.0.0/8"]  # Corporate VPN
enable_pod_security_standards        = true
```

### Production Environment

**Strict gating:**
- 2+ approvals required
- Security scans must pass
- Smoke tests must pass
- Change window enforcement (optional)

**Configuration:**
```hcl
# environments/production/terraform.tfvars
project_name = "acme"
environment  = "prod"

# HA configuration
system_node_group = {
  instance_types = ["t3.large"]
  min_size       = 3
  max_size       = 7
}

# Highly restricted
cluster_endpoint_public_access_cidrs = ["203.0.113.0/24"]  # Bastion only
enable_pod_security_standards        = true

# Full observability
enable_prometheus = true
enable_grafana    = true
enable_loki       = true
```

---

## Secrets in CI/CD

### NO Secrets in GitHub Secrets

Instead of storing AWS credentials in GitHub Secrets, use OIDC:

**[NO] OLD WAY (Insecure):**
```yaml
# Don't do this!
env:
  AWS_ACCESS_KEY_ID: ${{ secrets.AWS_ACCESS_KEY_ID }}
  AWS_SECRET_ACCESS_KEY: ${{ secrets.AWS_SECRET_ACCESS_KEY }}
```

**[OK] NEW WAY (Secure - OIDC):**
```yaml
# Do this instead
- name: Configure AWS Credentials
  uses: aws-actions/configure-aws-credentials@v4
  with:
    role-to-assume: arn:aws:iam::ACCOUNT:role/GitHubActions-Terraform-Dev
    aws-region: us-west-2
```

**What you MAY store in GitHub Secrets:**
- `AWS_ACCOUNT_ID` (not sensitive, just convenient)
- `SLACK_WEBHOOK_PROD` (webhook URLs)
- `INFRACOST_API_KEY` (for cost estimation tool)
- `ARGOCD_SERVER` (ArgoCD server URL)
- `ARGOCD_TOKEN` (ArgoCD API token - rotated regularly)

---

## Rollback Procedures

### Automatic Rollback on Failure

Add to workflow:
```yaml
- name: Terraform Apply
  id: apply
  run: terraform apply tfplan
  continue-on-error: true

- name: Rollback on Failure
  if: steps.apply.outcome == 'failure'
  run: |
    echo "Apply failed, running rollback"
    terraform state pull > current.tfstate.backup
    # Restore from last known good state
    aws s3 cp s3://terraform-state/last-good-state.tfstate current.tfstate
    terraform apply -auto-approve
```

### Manual Rollback

```bash
# Revert to previous commit
git revert HEAD
git push origin main

# This triggers pipeline to redeploy previous version
```

---

## Monitoring and Alerts

### Pipeline Monitoring

**CloudWatch alarms for pipeline failures:**
```bash
aws cloudwatch put-metric-alarm \
    --alarm-name "TerraformPipelineFailure-Prod" \
    --metric-name PipelineFailures \
    --namespace CI/CD \
    --statistic Sum \
    --period 300 \
    --evaluation-periods 1 \
    --threshold 1 \
    --comparison-operator GreaterThanThreshold \
    --alarm-actions arn:aws:sns:us-west-2:ACCOUNT:production-alerts
```

### Deployment Tracking

Log all deployments to CloudWatch:
```yaml
- name: Log Deployment
  run: |
    aws logs put-log-events \
      --log-group-name /aws/terraform/deployments \
      --log-stream-name production \
      --log-events timestamp=$(date +%s)000,message="Deployment completed for commit ${{ github.sha }}"
```

---

## Best Practices Summary

**DO:**
1. Use OIDC for AWS authentication (no static credentials)
2. Require manual approval for staging/production
3. Run security scans on every PR
4. Implement smoke tests after deployment
5. Use separate AWS accounts per environment (ideal)
6. Tag all resources with deployment metadata
7. Keep plan output in PR comments
8. Notify team on deployment completion

**DON'T:**
1. Store AWS access keys in GitHub Secrets
2. Auto-deploy to production without approval
3. Skip security scans
4. Deploy without testing
5. Use same AWS account for all environments
6. Ignore cost estimates
7. Deploy during business hours without change window
8. Skip deployment notifications

---

## Quick Reference

### Enable Manual Approval (GitHub Environments)

1. Go to repository Settings → Environments
2. Create environment (e.g., "production")
3. Enable "Required reviewers"
4. Add approvers (e.g., "platform-team")
5. Set minimum approvals (e.g., 2)
6. Optionally: Set wait timer (e.g., 5 minutes)

### Cost Estimation Setup

```bash
# Register for Infracost
infracost auth login

# Get API key
infracost configure get api_key

# Add to GitHub Secrets
gh secret set INFRACOST_API_KEY
```

---

## Next Steps

1. Set up GitHub Environments with manual approvals
2. Configure OIDC provider in AWS
3. Create IAM roles for each environment
4. Test pipeline in development
5. Add security scanning tools
6. Configure Slack notifications
7. Document deployment process for team

See [Deployment Runbook](./runbooks/DEPLOYMENT.md) for initial infrastructure deployment before setting up CI/CD.
