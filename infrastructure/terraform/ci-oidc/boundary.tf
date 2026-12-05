# =============================================================================
# Permissions Boundary: caps what the deploy role can ever do
# =============================================================================

# Permissions boundary = ceiling on what any role wearing it can do.
# Allow = the maximum service access. 
# Deny = specific escalation paths blocked.
data "aws_iam_policy_document" "deploy_permissions_boundary" {

  # Ceiling: broad service-level access for project resources
  statement {
    sid    = "AllowProjectServices"
    effect = "Allow"
    actions = [
      "ec2:*",
      "ecs:*",
      "ecr:*",
      "rds:*",
      "s3:*",
      "iam:*",
      "lambda:*",
      "logs:*",
      "events:*",
      "sns:*",
      "elasticloadbalancing:*",
      "secretsmanager:*",
      "cloudtrail:*",
      "guardduty:*",
      "securityhub:*",
      "route53:*",
      "acm:*",
      "kms:*",
      "sts:*"
    ]
    resources = ["*"]
  }

  # Deny creating/modifying roles without this boundary attached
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

  # Deny dangerous account-level actions that are never needed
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
  name        = "${local.project}-deploy-permissions-boundary"
  description = "Permissions boundary preventing privilege escalation from deploy role"
  policy      = data.aws_iam_policy_document.deploy_permissions_boundary.json

  tags = {
    Name = "${local.project}-deploy-permissions-boundary"
  }
}
