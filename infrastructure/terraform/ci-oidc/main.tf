/*
==============================================================================
CI/CD OIDC Stack: GitHub Actions Authentication
==============================================================================
Provisions OIDC federation for GitHub Actions CI/CD:
- OIDC identity provider for GitHub Actions
- Plan role: read-only, used on PR workflows for scans + terraform plan
- Deploy role: provisioning access with permissions boundary, used on merge to main

Files:
- main.tf       provider, derived locals, OIDC identity provider
- variables.tf  inputs (values in terraform.tfvars)
- roles.tf      plan + deploy roles (trust policies) and policy attachments
- policies.tf   permission policies, grouped by function
- boundary.tf   permissions boundary (ceiling for the deploy role and every role it creates)
- outputs.tf    ARNs used by the GitHub Actions workflows

Note: State is stored in the bucket created by bootstrap/, under its own key
(ci-oidc/terraform.tfstate), separate from the bootstrap and main stack state.
This stack is applied by an admin, never by CI, so the pipeline can't modify the
identity it runs as.
==============================================================================
*/

provider "aws" {
  region = var.region

  # Refuse to run against any other account
  allowed_account_ids = [var.account_id]
}

locals {
  # Constructed ARN to break circular dependency (boundary references itself)
  permissions_boundary_arn = "arn:aws:iam::${var.account_id}:policy/${var.project}-deploy-permissions-boundary"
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
    Name = "${var.project}-oidc-provider"
  }
}
