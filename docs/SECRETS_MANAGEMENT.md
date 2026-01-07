# Secrets Management & Rotation

**Last Updated:** 2025-12-14

This document describes how secrets are handled securely in the EKS platform with NO long-lived credentials.

---

## Architecture Overview

```
┌─────────────────────────────────────────────────────────────┐
│                    AWS Account                               │
│                                                              │
│  ┌────────────────────────────────────────────────────────┐ │
│  │ AWS Secrets Manager / SSM Parameter Store              │ │
│  │ - Application secrets (DB passwords, API keys)         │ │
│  │ - ArgoCD admin password                                │ │
│  │ - External service credentials                         │ │
│  │ - Automatic rotation enabled (where supported)         │ │
│  └────────────────────────────────────────────────────────┘ │
│                           ▲                                  │
│                           │ (IRSA - short-term tokens)       │
│                           │                                  │
│  ┌────────────────────────┴───────────────────────────────┐ │
│  │ EKS Cluster                                            │ │
│  │  ┌──────────────────────────────────────────────────┐ │ │
│  │  │ External Secrets Operator                        │ │ │
│  │  │ - Watches ExternalSecret CRDs                    │ │ │
│  │  │ - Fetches from Secrets Manager using IRSA        │ │ │
│  │  │ - Creates Kubernetes Secrets                     │ │ │
│  │  │ - Auto-refreshes every 1 hour (configurable)     │ │ │
│  │  └──────────────────────────────────────────────────┘ │ │
│  │                           ▼                            │ │
│  │  ┌──────────────────────────────────────────────────┐ │ │
│  │  │ Application Pods                                 │ │ │
│  │  │ - Mount secrets as files or env vars             │ │ │
│  │  │ - NO secrets in container images                 │ │ │
│  │  │ - NO secrets in Git                              │ │ │
│  │  └──────────────────────────────────────────────────┘ │ │
│  └────────────────────────────────────────────────────────┘ │
└──────────────────────────────────────────────────────────────┘
```

---

## Credentials Strategy: NO Long-Lived Credentials

### CRITICAL: We Use ONLY Short-Term Credentials

**All AWS access uses IRSA (IAM Roles for Service Accounts):**

| Component | Authentication Method | Credential Lifetime |
|-----------|----------------------|---------------------|
| External Secrets Operator | IRSA | 1 hour (auto-renewed) |
| AWS Load Balancer Controller | IRSA | 1 hour (auto-renewed) |
| External DNS | IRSA | 1 hour (auto-renewed) |
| Cert Manager | IRSA | 1 hour (auto-renewed) |
| Karpenter | IRSA | 1 hour (auto-renewed) |
| EKS Node IAM | Instance Profile | Session-based |
| Application Pods | IRSA (if needed) | 1 hour (auto-renewed) |

**What this means:**
- [OK] NO AWS access keys stored in cluster
- [OK] NO static credentials in environment variables
- [OK] Credentials automatically rotated every hour by AWS STS
- [OK] Automatic revocation when pod/service account is deleted
- [OK] Fine-grained permissions per service account

### How IRSA Works

```
1. Pod starts with service account annotation
   annotations:
     eks.amazonaws.com/role-arn: arn:aws:iam::ACCOUNT:role/my-app-role

2. EKS injects AWS STS token (JWT) into pod
   - Token valid for 1 hour
   - Automatically refreshed by AWS SDK

3. AWS SDK uses token to assume IAM role
   - Short-term credentials (Access Key ID, Secret, Session Token)
   - Scoped to specific IAM role permissions

4. Credentials auto-expire and refresh
   - No manual rotation needed
   - No stored credentials to leak
```

---

## Secret Types and Storage

### 1. Infrastructure Secrets (Terraform)

**ArgoCD Admin Password:**
```bash
# Create in AWS Secrets Manager
aws secretsmanager create-secret \
    --name my-company-prod-argocd-admin \
    --description "ArgoCD admin password" \
    --secret-string '{"password":"REPLACE_WITH_STRONG_PASSWORD"}' \
    --tags Key=Project,Value=eks-platform Key=Environment,Value=prod \
    --region us-west-2

# Enable automatic rotation (30 days)
aws secretsmanager rotate-secret \
    --secret-id my-company-prod-argocd-admin \
    --rotation-lambda-arn arn:aws:lambda:us-west-2:ACCOUNT:function:SecretsManagerRotation \
    --rotation-rules AutomaticallyAfterDays=30
```

**Reference in Terraform:**
```hcl
variable "argocd_admin_password_secret_arn" {
  description = "ARN of AWS Secrets Manager secret containing ArgoCD admin password"
  type        = string
  sensitive   = true
}
```

**NEVER in terraform.tfvars:**
```hcl
# WRONG - Never do this:
argocd_admin_password = "mypassword123"  # [NO] SECURITY VIOLATION

# CORRECT - Use ARN reference:
argocd_admin_password_secret_arn = "arn:aws:secretsmanager:us-west-2:123456789012:secret:my-company-prod-argocd-admin-abc123"  # [OK]
```

### 2. Application Secrets (External Secrets Operator)

**Create secret in AWS Secrets Manager:**
```bash
# Example: Database password
aws secretsmanager create-secret \
    --name prod/myapp/database \
    --description "Database credentials for myapp" \
    --secret-string '{
      "username": "myapp_user",
      "password": "STRONG_GENERATED_PASSWORD",
      "host": "mydb.cluster.us-west-2.rds.amazonaws.com",
      "port": "5432",
      "database": "myapp_prod"
    }' \
    --tags Key=Application,Value=myapp Key=Environment,Value=prod
```

**Create ExternalSecret in GitOps repo:**
```yaml
# In your GitOps repo: applications/myapp/external-secret.yaml
apiVersion: external-secrets.io/v1beta1
kind: ExternalSecret
metadata:
  name: myapp-database
  namespace: myapp
spec:
  refreshInterval: 1h  # Refresh every hour
  secretStoreRef:
    name: aws-secretsmanager
    kind: SecretStore
  target:
    name: myapp-database-secret
    creationPolicy: Owner
  data:
    - secretKey: username
      remoteRef:
        key: prod/myapp/database
        property: username
    - secretKey: password
      remoteRef:
        key: prod/myapp/database
        property: password
    - secretKey: host
      remoteRef:
        key: prod/myapp/database
        property: host
    - secretKey: connection-string
      remoteRef:
        key: prod/myapp/database
        property: connection_string
```

**SecretStore configuration (deployed via ArgoCD):**
```yaml
# In GitOps repo: platform-addons/external-secrets/secret-store.yaml
apiVersion: external-secrets.io/v1beta1
kind: SecretStore
metadata:
  name: aws-secretsmanager
  namespace: external-secrets
spec:
  provider:
    aws:
      service: SecretsManager
      region: us-west-2
      auth:
        jwt:
          serviceAccountRef:
            name: external-secrets
            namespace: external-secrets
```

**Use secret in application:**
```yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: myapp
spec:
  template:
    spec:
      containers:
      - name: app
        image: myapp:latest
        env:
        - name: DB_USERNAME
          valueFrom:
            secretKeyRef:
              name: myapp-database-secret  # Created by External Secrets Operator
              key: username
        - name: DB_PASSWORD
          valueFrom:
            secretKeyRef:
              name: myapp-database-secret
              key: password
```

---

## Secrets Rotation

### Automatic Rotation (AWS Secrets Manager)

**RDS Database Passwords:**
```bash
# Enable automatic rotation for RDS secret
aws secretsmanager rotate-secret \
    --secret-id prod/myapp/database \
    --rotation-lambda-arn arn:aws:lambda:us-west-2:ACCOUNT:function:SecretsManagerRDSPostgreSQLRotation \
    --rotation-rules AutomaticallyAfterDays=30

# AWS will:
# 1. Create new password
# 2. Update RDS user password
# 3. Update secret in Secrets Manager
# 4. External Secrets Operator automatically fetches new value (next refresh interval)
# 5. Kubernetes Secret updated
# 6. Application picks up new password (if configured to watch secret changes)
```

**Manual Rotation Process:**
```bash
# 1. Generate new secret value
NEW_PASSWORD=$(openssl rand -base64 32)

# 2. Update in AWS Secrets Manager
aws secretsmanager update-secret \
    --secret-id prod/myapp/api-key \
    --secret-string "{\"api_key\":\"${NEW_PASSWORD}\"}"

# 3. External Secrets Operator will automatically fetch within 1 hour
# OR force immediate refresh:
kubectl annotate externalsecret myapp-api-key \
    force-sync=$(date +%s) \
    -n myapp

# 4. Restart pods to pick up new secret (if needed)
kubectl rollout restart deployment/myapp -n myapp
```

### Rotation Schedule Recommendations

| Secret Type | Rotation Frequency | Method |
|-------------|-------------------|--------|
| Database passwords | 30 days | AWS Secrets Manager auto-rotation |
| API keys (external services) | 90 days | Manual rotation |
| TLS certificates | 90 days | Cert Manager (automatic) |
| ArgoCD admin password | 90 days | Manual rotation |
| Service account tokens (IRSA) | 1 hour | Automatic (AWS STS) |
| SSH keys (if any) | 90 days | Manual (avoid if possible) |

---

## Secret Rotation Impact Analysis

### Zero-Downtime Rotation

**For applications using External Secrets:**

1. **AWS Secrets Manager**: Secret updated
2. **External Secrets Operator**: Detects change within refresh interval (default: 1h)
3. **Kubernetes Secret**: Updated in-place
4. **Application pods**:
   - If mounting as volume: Changes reflected immediately (kubelet sync)
   - If using env vars: Requires pod restart

**Best Practice - Use Volume Mounts:**
```yaml
spec:
  containers:
  - name: app
    volumeMounts:
    - name: secrets
      mountPath: /etc/secrets
      readOnly: true
  volumes:
  - name: secrets
    secret:
      secretName: myapp-database-secret
```

Application reads from `/etc/secrets/password` - updates automatically.

### Rotation Testing Checklist

Before implementing rotation:

- [ ] Test secret update in dev environment
- [ ] Verify External Secrets Operator fetches new value
- [ ] Confirm application picks up new secret without downtime
- [ ] Test rollback procedure
- [ ] Document impact on dependent services
- [ ] Set up monitoring for failed secret fetches
- [ ] Create runbook for emergency rotation

---

## Security Best Practices

### DO's

1. **Store ALL secrets in AWS Secrets Manager or SSM Parameter Store**
   - Never in Git
   - Never in container images
   - Never in environment variables (in manifest files)

2. **Use IRSA for all AWS access**
   - No Access Keys/Secret Keys in cluster
   - Short-term credentials only

3. **Enable encryption at rest**
   - EKS secrets encrypted with KMS (configured)
   - Secrets Manager encrypted by default

4. **Implement least-privilege access**
   - IAM policies scoped to specific secrets
   - Kubernetes RBAC for ExternalSecrets

5. **Enable audit logging**
   - CloudTrail for Secrets Manager access
   - EKS audit logs for secret access

6. **Use separate secrets per environment**
   ```
   dev/myapp/database
   staging/myapp/database
   prod/myapp/database
   ```

### DON'Ts

1. **NEVER commit secrets to Git**
   ```bash
   # Wrong:
   apiVersion: v1
   kind: Secret
   data:
     password: bXlwYXNzd29yZA==  # [NO] Base64 is not encryption!

   # Correct:
   apiVersion: external-secrets.io/v1beta1
   kind: ExternalSecret  # [OK] References AWS Secrets Manager
   ```

2. **NEVER use long-lived AWS credentials**
   ```yaml
   # Wrong:
   env:
   - name: AWS_ACCESS_KEY_ID
     value: "AKIAIOSFODNN7EXAMPLE"  # [NO] Static credential

   # Correct:
   serviceAccountName: my-app  # [OK] Uses IRSA
   ```

3. **NEVER store secrets in ConfigMaps**
   ```yaml
   # Wrong:
   kind: ConfigMap
   data:
     database_password: "mypassword"  # [NO] ConfigMaps are not encrypted
   ```

4. **NEVER use default service accounts with secrets**
   ```yaml
   # Wrong:
   serviceAccountName: default  # [NO] Overly permissive

   # Correct:
   serviceAccountName: myapp-sa  # [OK] Dedicated SA with minimal permissions
   ```

---

## Monitoring and Alerts

### Metrics to Monitor

**External Secrets Operator:**
```promql
# Failed secret syncs
sum(rate(externalsecret_sync_calls_error[5m])) by (name, namespace)

# Secret age (time since last successful sync)
time() - externalsecret_sync_calls_success

# Secrets not syncing
externalsecret_status_condition{condition="Ready",status="False"}
```

**AWS Secrets Manager:**
```bash
# CloudWatch alarms for rotation failures
aws cloudwatch put-metric-alarm \
    --alarm-name "SecretsManager-RotationFailed" \
    --metric-name RotationFailure \
    --namespace AWS/SecretsManager \
    --statistic Sum \
    --period 300 \
    --evaluation-periods 1 \
    --threshold 1 \
    --comparison-operator GreaterThanThreshold
```

### Alert Conditions

1. ExternalSecret sync failure > 2 consecutive attempts
2. Secret not rotated in > rotation period + 7 days
3. Secrets Manager API errors
4. IRSA assume role failures
5. Kubernetes secret not found errors in pod logs

---

## Emergency Procedures

### Immediate Secret Rotation (Suspected Compromise)

```bash
#!/bin/bash
# Emergency rotation script

SECRET_NAME="prod/myapp/database"
NAMESPACE="myapp"
EXTERNALSECRET_NAME="myapp-database"

# 1. Generate new password
NEW_PASSWORD=$(openssl rand -base64 32)

# 2. Update database with new password (example for PostgreSQL)
PGPASSWORD="${OLD_PASSWORD}" psql -h mydb.cluster.us-west-2.rds.amazonaws.com \
    -U admin -d postgres \
    -c "ALTER USER myapp_user WITH PASSWORD '${NEW_PASSWORD}';"

# 3. Update Secrets Manager
aws secretsmanager update-secret \
    --secret-id "${SECRET_NAME}" \
    --secret-string "{\"password\":\"${NEW_PASSWORD}\"}"

# 4. Force immediate sync in External Secrets
kubectl annotate externalsecret "${EXTERNALSECRET_NAME}" \
    force-sync=$(date +%s) \
    -n "${NAMESPACE}" \
    --overwrite

# 5. Wait for sync
sleep 10

# 6. Restart application pods
kubectl rollout restart deployment/myapp -n "${NAMESPACE}"

# 7. Verify
kubectl rollout status deployment/myapp -n "${NAMESPACE}"

echo "Emergency rotation complete for ${SECRET_NAME}"
```

### Leaked Credential Response

If a credential is leaked:

1. **Immediately rotate** using emergency procedure above
2. **Revoke access** if possible (e.g., API key revocation)
3. **Check audit logs** for unauthorized access
4. **Notify security team**
5. **Document incident** in post-mortem
6. **Review and update** access controls

---

## Integration with CI/CD

See [CI/CD Pipeline](./CI_CD_PIPELINE.md) for how secrets are handled in the deployment pipeline.

**Key points:**
- CI/CD uses OIDC (short-term credentials) to access AWS
- No AWS access keys in GitHub Actions secrets
- Secrets referenced by ARN, never by value
- Separate IAM roles per environment (dev/staging/prod)

---

## Compliance and Audit

### Audit Trail

All secret access is logged:

1. **AWS CloudTrail**: Secrets Manager API calls
   - Who accessed which secret
   - When it was accessed
   - From which IP/service

2. **EKS Audit Logs**: Kubernetes secret access
   - Which pod accessed which secret
   - RBAC authorization decisions

3. **External Secrets Operator Logs**: Sync operations
   ```bash
   kubectl logs -n external-secrets \
       -l app.kubernetes.io/name=external-secrets \
       --tail=100
   ```

### Compliance Reports

**Generate secret rotation report:**
```bash
# List all secrets and their rotation status
aws secretsmanager list-secrets \
    --query 'SecretList[*].[Name,LastRotatedDate,RotationEnabled]' \
    --output table

# Find secrets not rotated in 90 days
aws secretsmanager list-secrets \
    --query "SecretList[?LastRotatedDate<='$(date -u -d '90 days ago' +%Y-%m-%dT%H:%M:%SZ)'].[Name,LastRotatedDate]" \
    --output table
```

---

## Reference IAM Policies

### External Secrets Operator IRSA Policy

```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Action": [
        "secretsmanager:GetResourcePolicy",
        "secretsmanager:GetSecretValue",
        "secretsmanager:DescribeSecret",
        "secretsmanager:ListSecretVersionIds"
      ],
      "Resource": "arn:aws:secretsmanager:us-west-2:ACCOUNT:secret:prod/*"
    },
    {
      "Effect": "Allow",
      "Action": [
        "secretsmanager:ListSecrets"
      ],
      "Resource": "*"
    },
    {
      "Effect": "Allow",
      "Action": [
        "ssm:GetParameter",
        "ssm:GetParameters",
        "ssm:GetParametersByPath"
      ],
      "Resource": "arn:aws:ssm:us-west-2:ACCOUNT:parameter/prod/*"
    }
  ]
}
```

**Note:** Policy is scoped to `prod/*` prefix for production environment. Create separate policies for dev/staging.

---

## Secrets Inventory Template

Maintain an inventory of all secrets:

| Secret Name | Type | Location | Owner | Rotation | Last Rotated | Notes |
|-------------|------|----------|-------|----------|--------------|-------|
| prod/myapp/database | RDS Password | Secrets Manager | Platform Team | Auto (30d) | 2025-12-01 | - |
| prod/myapp/api-key | API Key | Secrets Manager | App Team | Manual (90d) | 2025-11-15 | External service X |
| prod/argocd-admin | Password | Secrets Manager | Platform Team | Manual (90d) | 2025-10-01 | Admin access |

---

## Summary

**This platform implements security best practices:**

- [OK] **NO long-lived credentials** - IRSA provides 1-hour tokens
- [OK] **Centralized secret storage** - AWS Secrets Manager
- [OK] **Automatic synchronization** - External Secrets Operator
- [OK] **Rotation capability** - Both automatic and manual
- [OK] **Encryption at rest** - KMS for EKS, default for Secrets Manager
- [OK] **Audit logging** - CloudTrail + EKS audit logs
- [OK] **Least privilege** - Scoped IAM policies per service account

**No secrets are ever:**
- Stored in Git repositories
- Hardcoded in container images
- Stored as static AWS access keys
- Visible in plaintext in manifests

All secrets flow from AWS Secrets Manager → External Secrets Operator → Kubernetes Secrets → Application Pods, with IRSA providing short-term credentials at every step.
