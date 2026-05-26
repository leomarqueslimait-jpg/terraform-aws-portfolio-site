# Terraform AWS Portfolio Site

## Project Overview

The goal of this project is to mimic a modern workflow of a team working on a static website with full automation, where the same template can be reused across different projects. CloudFront delivers content faster to users in the US, Europe, and South America. The static website contains a contact form — when submitted, API Gateway triggers a Lambda function which stores the submission in a DynamoDB table. Route53 manages the custom domain with automatic DNS validation via ACM.

This project is split into three layers: **Bootstrap**, **Modules**, and **Infrastructure**. Bootstrap is applied once by a DevOps engineer before the pipeline takes over. Modules are reusable building blocks. Infrastructure wires the modules together into the deployed environment.

## Why OIDC and IAM roles live in bootstrap, not as a module

The initial design had OIDC and IAM roles inside `modules/oidc/` called from `infra/`. This created a deadlock — the pipeline needs the roles to exist to run `infra/`, but the roles only exist after `infra/` runs.

Moving them to bootstrap as flat resources (not a module) solves this cleanly:

- **Not a module** — modules make sense when code is reused across multiple callers. OIDC and the two GitHub Actions roles are only ever created once, in one place. A module would add indirection with no benefit.
- **Flat resources in bootstrap** — the OIDC provider and both IAM roles live directly in `bootstrap/main.tf`, created once locally before the pipeline ever runs.
- **Reusability without hardcoding** — instead of passing `static_website_bucket_arn` and `cloudfront_distribution_arn` as inputs (which don't exist at bootstrap time), the bucket name is derived from a local and CloudFront permissions are scoped broadly to all distributions in the account.
- **Automatic cache invalidation** — every push to main triggers the deploy role to run `cloudfront create-invalidation`, purging only updated objects so users always get the latest version and never stale cached content. This is why the deploy role needs `cloudfront:CreateInvalidation` — scoped to all distributions in the account, which is an accepted tradeoff since the action is non-destructive.

---

## Architecture

```
User
 └── Route53 (DNS)
      └── CloudFront (CDN - cache + HTTPS)
           ├── S3 (static site files)
           └── API Gateway (contact form)
                └── Lambda (form handler)
                     └── DynamoDB (contact storage)
```

---

## Project Structure

```
terraform-aws-portfolio-site/
├── bootstrap/          # Run once locally before pipeline
├── infra/              # Managed by CI/CD pipeline
├── modules/
│   ├── s3/             # Static site bucket
│   ├── cloudfront/     # CDN + bucket policy
│   ├── route53/        # Domain, ACM certificate, DNS records
│   ├── api_gateway/    # Contact form API
│   ├── lambda/         # Form handler function
│   ├── iam/            # Lambda execution role
│   ├── dynamodb/       # Contact form storage
│   └── ses/            # Domain email via SES + Gmail (optional)
└── .github/
    └── workflows/
        └── deploy.yml  # CI/CD pipeline
```

---

## Bootstrap

Bootstrap is applied **once locally** by a DevOps engineer before the pipeline can run. It creates the foundational resources that the pipeline depends on to authenticate with AWS.

### What bootstrap creates

**S3 state bucket** — stores Terraform state for both bootstrap and infra. Uses `use_lockfile = true` instead of DynamoDB for state locking, storing the lock file directly in S3 alongside the state.

**OIDC Provider** — registers GitHub as a trusted identity provider in AWS. This allows GitHub Actions to authenticate with AWS using short-lived tokens instead of long-lived access keys stored in secrets.

**Role 1 — `github-actions-terraform`** — broad permissions scoped to this project's infrastructure. Used by the Terraform job to run `plan` and `apply` on every push to main.

**Role 2 — `github-actions-deploy`** — minimal permissions. Used by the deploy job to sync site files to S3 and invalidate the CloudFront cache. If this role were ever compromised, an attacker could only touch site files — not infrastructure.

### How OIDC authentication works

```
1. Push to main triggers GitHub Actions
2. GitHub generates a short-lived OIDC token for the repo
3. Pipeline sends token to AWS STS to assume the role
4. AWS verifies the token against two conditions:
   - aud == "sts.amazonaws.com"
   - sub matches your specific repo on the main branch
5. AWS issues temporary credentials (expire after job finishes)
6. Pipeline uses credentials to run Terraform or deploy site
```

No long-lived AWS credentials are stored in GitHub secrets.

### IAM permission scoping

Bootstrap scopes S3 permissions to the site bucket name. CloudFront permissions remain broad — scoped to all distributions in the account — because `cloudfront:CreateInvalidation` is non-destructive and the CloudFront ARN isn't known until after infra runs.

---

## Modules

### `modules/s3`

Creates the private static site bucket with all public access blocked. Outputs `bucket_id`, `bucket_arn`, and `bucket_regional_domain_name` which are passed to the CloudFront module.

### `modules/cloudfront`

Creates the CloudFront distribution with an Origin Access Control (OAC) so only CloudFront can read from the private S3 bucket — users never hit S3 directly. Also attaches the bucket policy granting CloudFront access. Outputs `distribution_id`, `distribution_arn`, and `distribution_domain` which are passed to the Route53 and IAM modules.

### `modules/route53`

Creates the ACM certificate with DNS validation, Route53 CNAME records for validation, and A records pointing the apex and `www` domains to CloudFront. The ACM certificate is created in `us-east-1` regardless of the main region, as required by CloudFront.

### `modules/api_gateway`

Creates a REST API with a `/contacts` POST endpoint that proxies to Lambda, and an OPTIONS endpoint for CORS preflight. Deploys to a `prod` stage.

### `modules/lambda`

Packages and deploys the Python contact form handler. Receives form submissions from API Gateway and writes them to DynamoDB.

### `modules/iam`

Creates the Lambda execution role with permissions to write to DynamoDB and publish CloudWatch logs.

### `modules/dynamodb`

Creates the contacts table with TTL enabled on `expires_at` so old submissions are automatically purged.

### `modules/ses` _(optional)_

This module is optional. It is only needed if the client wants a professional email address at their domain (e.g. `contact@theirdomain.com`) without paying for an external provider like Google Workspace. If the client already has a domain email through an external provider, skip this module and remove it from `infra/main.tf`.

When included, it provisions the following:

- **SES domain identity** — verifies domain ownership with AWS
- **DKIM records** — three Route53 CNAME records that allow receiving mail servers to verify email authenticity
- **SPF record** — Route53 TXT record at the apex domain authorizing SES to send on behalf of the domain
- **MAIL FROM subdomain** — sets `mail.<domain>` as the envelope sender so outbound email doesn't show `amazonses.com` in headers
- **DMARC record** — policy record for handling emails that fail SPF/DKIM checks
- **IAM SMTP user** — an IAM user with `ses:SendRawEmail` permission whose access key is converted into SES SMTP credentials for use with Gmail

#### Requesting SES production access

SES starts in sandbox mode, which restricts sending to verified addresses only. Before using SES to send real email, submit a production access request in the AWS console under **SES → Account dashboard → Request production access**. AWS typically responds within 24 hours.

#### Wiring Gmail as the email client

Once production access is granted, Gmail can be configured to send from the domain address using SES as the SMTP relay — no external email provider required.

**1. Retrieve SMTP credentials**

```bash
terraform output -raw smtp_username   # SMTP username
terraform output -raw smtp_secret     # raw IAM secret key
```

**2. Derive the SMTP password**

SES SMTP passwords are derived from the IAM secret key using HMAC-SHA256. Run this one-liner in the `infra/` directory:

```bash
python3 -c "
import hmac, hashlib, base64
secret = '$(terraform output -raw smtp_secret)'
key = ('AWS4' + secret).encode('utf-8')
h = hmac.new(key, b'SendRawEmail', digestmod=hashlib.sha256)
print(base64.b64encode(h.digest()).decode('utf-8'))
"
```

Save the output — this is the SMTP password.

**3. Add the domain address in Gmail**

Go to **Settings → See all settings → Accounts and Import → Send mail as → Add another email address**

- Name: client's name
- Email: `contact@theirdomain.com` (or any address at the domain)
- Treat as alias: unchecked

**4. Configure the SMTP server**

| Field | Value |
|---|---|
| SMTP server | `email-smtp.<region>.amazonaws.com` |
| Port | `587` |
| TLS | Yes (STARTTLS) |
| Username | value from step 1 |
| Password | value from step 2 |

Gmail will send a verification email to confirm the address, after which the domain address is available as a sender when composing.

> **Note:** SES handles outbound email only. Inbound email (replies sent to the domain address) requires a separate mail receiving configuration and is not provisioned by this module.

---

## CI/CD Pipeline

Every push to `main` triggers the GitHub Actions pipeline:

```
Push to main
    ↓
┌─────────────────────────────────┐
│  Job 1: terraform               │
│  assumes github-actions-terraform│
│                                 │
│  terraform init                 │
│  terraform plan                 │
│  terraform apply                │
└─────────────────┬───────────────┘
                  │ needs: terraform
┌─────────────────▼───────────────┐
│  Job 2: deploy                  │
│  assumes github-actions-deploy  │
│                                 │
│  aws s3 sync site/ → S3         │
│  cloudfront create-invalidation │
└─────────────────────────────────┘
```

Job 2 only runs after Job 1 succeeds — site files are never deployed on top of a failed infrastructure apply.

---

## Order of Operations

### First time setup (local)

```bash
# 1. Apply bootstrap
cd bootstrap
terraform apply
terraform output -raw terraform_role_arn   # copy to GitHub secret TERRAFORM_ROLE_ARN
terraform output -raw deploy_role_arn      # copy to GitHub secret DEPLOY_ROLE_ARN

# 2. Add GitHub secrets
TERRAFORM_ROLE_ARN           ← from bootstrap output
DEPLOY_ROLE_ARN              ← from bootstrap output
BUCKET_NAME                  ← from infra output after first apply
CLOUDFRONT_DISTRIBUTION_ID   ← from infra output after first apply

# 3. Initialise infra backend
cd infra
cp backend.hcl.example backend.hcl
# edit backend.hcl with your state bucket name
terraform init -backend-config=backend.hcl
terraform apply

# 4. Add remaining secrets from infra outputs
terraform output -raw s3_bucket_name
terraform output -raw cloudfront_distribution_id
```

### Every push to main after that

The pipeline handles everything automatically.

---

## Reusability

This template is designed to be reused across projects. To deploy for a different project:

1. Fork the repo
2. Run bootstrap with your own `terraform.tfvars`
3. Fill in `infra/terraform.tfvars` and `infra/backend.hcl`
4. Add GitHub secrets
5. Push to main

No hardcoded account IDs, bucket names, or ARNs in the codebase — all environment-specific values are injected via `tfvars` files which are gitignored.

---

## Design Decisions and Technical Notes

### IAM scoping vs Terraform's S3 backend behavior

Scoping the Terraform role to a single state file path is not achievable due to how the S3 backend operates. On every `terraform init`, the backend issues `ListBucket` calls against the `env:/` prefix to detect workspaces and against the parent prefix to verify state file existence. `ListBucket` is a bucket-level permission in AWS — it cannot be scoped to a specific object key.

The correct permission split is:
- Object-level actions (`GetObject`, `PutObject`, `DeleteObject`) → scoped to the project prefix with `/*`
- `ListBucket` → bucket-level, constrained via a prefix condition to limit visibility

Isolation between projects is enforced at the object-action level. Even with `ListBucket` granted broadly, a role scoped to one prefix cannot read or write another project's state.

### Bootstrap must be applied locally before pipeline changes take effect

IAM policy changes in `bootstrap/main.tf` do not take effect until `terraform apply` is run locally. The pipeline assumes a role and receives whatever permissions are attached to it in AWS at runtime — not what exists in local configuration files.

A `403 AccessDenied` from the pipeline after a bootstrap change is the expected symptom. If the pipeline fails on S3 operations but the same role works via the AWS CLI locally, verify that bootstrap has been applied since the last IAM modification.

Operational rule:
- `bootstrap/` changes → apply locally before pushing; this layer controls authentication and state storage that everything else depends on
- `infra/` changes → handled entirely by the pipeline

### OIDC and IAM roles belong in bootstrap, not in a module

Placing the OIDC provider and IAM roles inside a module called from `infra/` creates a circular dependency — the pipeline requires the roles to exist before it can run `infra/`, but the roles only exist after `infra/` applies. Bootstrap breaks this cycle by provisioning authentication infrastructure once, locally, before the pipeline is active.

CloudFront permissions are intentionally kept broad at the account level rather than scoped to a specific distribution ARN. The distribution does not exist at bootstrap time, so the ARN is not available. `cloudfront:CreateInvalidation` is a non-destructive action, making this an acceptable tradeoff.

---

## GitHub Secrets Reference

| Secret | Description |
|---|---|
| `TERRAFORM_ROLE_ARN` | IAM role for Terraform job — from `bootstrap` output |
| `DEPLOY_ROLE_ARN` | IAM role for deploy job — from `bootstrap` output |
| `BUCKET_NAME` | S3 static site bucket name — from `infra` output |
| `CLOUDFRONT_DISTRIBUTION_ID` | CloudFront distribution ID — from `infra` output |

### API Gateway CORS and Lambda invocation permissions

CORS errors surfaced in the browser during end-to-end testing of the contact form. The Lambda function was returning the correct headers, and the OPTIONS integration response was properly configured with `aws_api_gateway_method_response` and `aws_api_gateway_integration_response`. The `create_before_destroy = true` lifecycle rule was also in place on the deployment resource to prevent stage detachment errors during updates.

The root cause was in the `aws_lambda_permission` resource:

```hcl
# Incorrect — .arn does not match what API Gateway checks, and path was wrong
source_arn = "${aws_api_gateway_rest_api.contacts.arn}/prod/POST/contact"

# Correct
source_arn = "${aws_api_gateway_rest_api.contacts.execution_arn}/*/POST/contacts"
```

`execution_arn` is the ARN AWS validates when API Gateway attempts to invoke Lambda. Using `.arn` produces a permission that never matches, causing API Gateway to return a 500 before Lambda is invoked — which means no CloudWatch log group is created and no Lambda logs are available for debugging. The CORS error in the browser was a symptom of this upstream failure, not a CORS misconfiguration.

Diagnostic rule: if no CloudWatch log group exists for a Lambda after several invocations, the function has never been called. The issue is in the API Gateway invocation permission, not the function code.

A `triggers` block using `sha1(jsonencode([...]))` is applied to the deployment resource to ensure API Gateway redeployments occur whenever integration or method configuration changes. Without this, the stage continues serving the previous deployment snapshot regardless of configuration updates. The hash is deterministic — identical configuration produces the same value, so no unnecessary redeployments occur.
