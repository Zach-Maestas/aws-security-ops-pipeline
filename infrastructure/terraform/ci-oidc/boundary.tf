# =============================================================================
# Permissions Boundary: caps what the deploy role can ever do
# =============================================================================

# Permissions boundary = ceiling on what any role wearing it can do
# (the deploy role and every role it creates).
# Allow = the maximum service access.
# Deny  = specific escalation paths blocked.
data "aws_iam_policy_document" "deploy_permissions_boundary" {
  # Ceiling: service access for project workloads (IAM and STS handled separately below)
  statement {
    sid    = "AllowProjectServices"
    effect = "Allow"
    actions = [
      "ec2:*", "ecs:*", "ecr:*", "rds:*", "s3:*",
      "lambda:*", "logs:*", "events:*", "sns:*",
      "elasticloadbalancing:*", "secretsmanager:*",
      "cloudtrail:*", "guardduty:*", "securityhub:*",
      "route53:*", "acm:*", "kms:*"
    ]
    resources = ["*"]
  }

  # IAM writes: project roles and policies only.
  # Without this, a role created by the deploy role could be given account-wide IAM.
  statement {
    sid     = "AllowIAMProjectOnly"
    effect  = "Allow"
    actions = ["iam:*"]
    resources = [
      "arn:aws:iam::${var.account_id}:role/${var.project}-*",
      "arn:aws:iam::${var.account_id}:policy/${var.project}-*"
    ]
  }

  # IAM reads anywhere (terraform refresh, managed policy lookups)
  statement {
    sid       = "AllowIAMRead"
    effect    = "Allow"
    actions   = ["iam:Get*", "iam:List*"]
    resources = ["*"]
  }

  # Remediation Lambda: detach policies from any role (removes permissions only)
  statement {
    sid       = "AllowIAMRemediation"
    effect    = "Allow"
    actions   = ["iam:DetachRolePolicy"]
    resources = ["arn:aws:iam::${var.account_id}:role/*"]
  }

  # Every role created must carry this boundary; it can't be removed or swapped
  statement {
    sid    = "DenyRoleCreationWithoutBoundary"
    effect = "Deny"
    actions = [
      "iam:CreateRole",
      "iam:PutRolePermissionsBoundary",
      "iam:DeleteRolePermissionsBoundary"
    ]
    resources = ["*"]
    condition {
      test     = "StringNotEquals"
      variable = "iam:PermissionsBoundary"
      values   = [local.permissions_boundary_arn]
    }
  }

  # The boundary and CI policies can't be rewritten
  statement {
    sid    = "DenyEditingProtectedPolicies"
    effect = "Deny"
    actions = [
      "iam:CreatePolicyVersion", "iam:DeletePolicyVersion",
      "iam:SetDefaultPolicyVersion", "iam:DeletePolicy"
    ]
    resources = [
      local.permissions_boundary_arn,
      "arn:aws:iam::${var.account_id}:policy/${var.project}-github-actions-*",
      "arn:aws:iam::${var.account_id}:policy/${var.project}-terraform-state-access",
    ]
  }

  # CI roles can't modify themselves or each other
  statement {
    sid    = "DenyModifyingCIRoles"
    effect = "Deny"
    actions = [
      "iam:AttachRolePolicy", "iam:DetachRolePolicy",
      "iam:PutRolePolicy", "iam:DeleteRolePolicy",
      "iam:UpdateAssumeRolePolicy", "iam:UpdateRole", "iam:DeleteRole",
      "iam:PutRolePermissionsBoundary", "iam:DeleteRolePermissionsBoundary"
    ]
    resources = ["arn:aws:iam::${var.account_id}:role/${var.project}-github-actions-*"]
  }

  # No admin-level managed policies on any role
  statement {
    sid       = "DenyAttachingAdminPolicies"
    effect    = "Deny"
    actions   = ["iam:AttachRolePolicy"]
    resources = ["*"]
    condition {
      test     = "ArnEquals"
      variable = "iam:PolicyARN"
      values = [
        "arn:aws:iam::aws:policy/AdministratorAccess",
        "arn:aws:iam::aws:policy/IAMFullAccess",
        "arn:aws:iam::aws:policy/PowerUserAccess",
      ]
    }
  }

  # Account-level identity actions that are never needed
  statement {
    sid    = "DenyAccountEscalation"
    effect = "Deny"
    actions = [
      "iam:CreateUser",
      "iam:CreateAccessKey",
      "iam:CreateLoginProfile",
      "iam:UpdateAccountPasswordPolicy",
      "iam:CreateOpenIDConnectProvider",
      "iam:DeleteOpenIDConnectProvider",
      "iam:UpdateOpenIDConnectProviderThumbprint",
      "organizations:*",
      "account:*"
    ]
    resources = ["*"]
  }
}

resource "aws_iam_policy" "deploy_permissions_boundary" {
  name        = "${var.project}-deploy-permissions-boundary"
  description = "Permissions boundary preventing privilege escalation from deploy role"
  policy      = data.aws_iam_policy_document.deploy_permissions_boundary.json

  tags = {
    Name = "${var.project}-deploy-permissions-boundary"
  }
}
