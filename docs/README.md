# Documentation Directory

This directory contains all project documentation.

## Quick Navigation

### Getting Started
- **[GETTING_STARTED.md](./GETTING_STARTED.md)** - Fast-track deployment guide (<1 hour)
- **[PROJECT_SUMMARY.md](./PROJECT_SUMMARY.md)** - What's built and what's next

### Architecture & Design
- **[PROJECT_ARCHITECTURE.md](./PROJECT_ARCHITECTURE.md)** - Detailed architecture and design decisions

### Security
- **[SECRETS_MANAGEMENT.md](./SECRETS_MANAGEMENT.md)** - Complete secrets handling guide
  - IRSA (short-term credentials) - NO long-lived credentials
  - External Secrets Operator integration
  - Automatic and manual rotation procedures
  - Emergency rotation playbooks

### Operations
- **[runbooks/DEPLOYMENT.md](./runbooks/DEPLOYMENT.md)** - Step-by-step deployment runbook
- **[CI_CD_PIPELINE.md](./CI_CD_PIPELINE.md)** - CI/CD with GitHub Actions, OIDC, and branch gating

### Reference
- **[DOCUMENTATION_AUDIT.md](./DOCUMENTATION_AUDIT.md)** - Documentation accuracy verification

---

## Documentation by Audience

### New Users / DevOps Engineers
1. Start with [GETTING_STARTED.md](./GETTING_STARTED.md)
2. Follow [runbooks/DEPLOYMENT.md](./runbooks/DEPLOYMENT.md) for detailed steps
3. Review [SECRETS_MANAGEMENT.md](./SECRETS_MANAGEMENT.md) for security

### Platform Engineers / SREs
1. Review [PROJECT_ARCHITECTURE.md](./PROJECT_ARCHITECTURE.md)
2. Set up [CI_CD_PIPELINE.md](./CI_CD_PIPELINE.md)
3. Implement [SECRETS_MANAGEMENT.md](./SECRETS_MANAGEMENT.md) best practices

### Security Teams
1. Read [SECRETS_MANAGEMENT.md](./SECRETS_MANAGEMENT.md) thoroughly
2. Review security sections in [PROJECT_ARCHITECTURE.md](./PROJECT_ARCHITECTURE.md)
3. Audit [CI_CD_PIPELINE.md](./CI_CD_PIPELINE.md) for compliance

### Architects / Team Leads
1. Read [PROJECT_SUMMARY.md](./PROJECT_SUMMARY.md) for overview
2. Study [PROJECT_ARCHITECTURE.md](./PROJECT_ARCHITECTURE.md) for decisions
3. Review [DOCUMENTATION_AUDIT.md](./DOCUMENTATION_AUDIT.md) for completeness

---

## File Organization

```
docs/
├── README.md                    (this file)
├── GETTING_STARTED.md           Quick start guide
├── PROJECT_SUMMARY.md           Project overview
├── PROJECT_ARCHITECTURE.md      Architecture details
├── SECRETS_MANAGEMENT.md        Security and secrets
├── CI_CD_PIPELINE.md           CI/CD implementation
├── DOCUMENTATION_AUDIT.md       Accuracy verification
└── runbooks/
    └── DEPLOYMENT.md            Deployment runbook
```

---

## Contributing to Documentation

When updating documentation:
1. Keep cross-references updated
2. Update the CHANGELOG.md in project root
3. Maintain consistency across all docs
4. Run accuracy verification (see DOCUMENTATION_AUDIT.md)
5. Follow guidelines in ../CLAUDE.md

---

**Back to main README:** [../README.md](../README.md)
