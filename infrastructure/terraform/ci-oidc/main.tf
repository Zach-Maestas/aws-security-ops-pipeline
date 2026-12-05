/*
==============================================================================
CI/CD OIDC Stack: GitHub Actions Authentication
==============================================================================
Provisions OIDC federation for GitHub Actions CI/CD:
- OIDC identity provider for GitHub Actions
- Plan role: read-only, used on PR workflows for scans + terraform plan
- Deploy role: provisioning access with permissions boundary, used on merge to main

Files:
- main.tf      provider, locals, OIDC identity provider
- roles.tf     plan + deploy roles (trust policies) and policy attachments
- policies.tf  permission policies, grouped by function
- boundary.tf  permissions boundary (ceiling for the deploy role and every role it creates)

Note: State lives in S3 under its own key (ci-oidc/), separate from the main stack.
This stack is applied by an admin, never by CI, so the pipeline can't modify the
identity it runs as. OIDC least privilege demonstrates production practices:
no root access for GitHub Actions, no privilege escalation, no stored AWS credentials.
==============================================================================
*/

provider "aws" {
  region = "us-east-1"
}

locals {
  region     = "us-east-1"
  account_id = "124355647999"
  project    = "secops-pipeline"
  github_sub = "repo:Zach-Maestas@135179050/aws-security-ops-pipeline@1149350582"

  # State bucket is named after the repo; resources use the project prefix above
  state_bucket = "aws-security-ops-pipeline-tfstate"
  state_key    = "dev/terraform.tfstate"

  # Constructed ARN to break circular dependency (boundary references itself)
  permissions_boundary_arn = "arn:aws:iam::${local.account_id}:policy/${local.project}-deploy-permissions-boundary"
}

# =============================================================================
# OIDC Identity Provider
# =============================================================================

resource "aws_iam_openid_connect_provider" "github_actions" {
  url = "https://token.actions.githubusercontent.com"

  client_id_list = [
    "sts.amazonaws.com"
  ]

  tags = {
    Name = "${local.project}-oidc-provider"
  }
}
