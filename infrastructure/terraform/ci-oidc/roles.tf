# =============================================================================
# Plan Role: PR workflows (scan + terraform plan)
# =============================================================================

resource "aws_iam_role" "github_actions_plan" {
  name = "${var.project}-github-actions-plan"

  # Trust policy: only pull_request runs from this exact repo (immutable owner/repo IDs)
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Federated = aws_iam_openid_connect_provider.github_actions.arn
        }
        Action = "sts:AssumeRoleWithWebIdentity"
        Condition = {
          StringEquals = {
            "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com"
            "token.actions.githubusercontent.com:sub" = "${var.github_sub}:pull_request"
          }
        }
      }
    ]
  })

  tags = {
    Name = "${var.project}-github-actions-plan"
  }
}

resource "aws_iam_role_policy_attachment" "plan_state" {
  role       = aws_iam_role.github_actions_plan.name
  policy_arn = aws_iam_policy.terraform_state.arn
}

resource "aws_iam_role_policy_attachment" "plan_permissions" {
  role       = aws_iam_role.github_actions_plan.name
  policy_arn = aws_iam_policy.plan_permissions.arn
}

# =============================================================================
# Deploy Role: merge-to-main workflows (terraform apply + ECR push)
# =============================================================================

resource "aws_iam_role" "github_actions_deploy" {
  name = "${var.project}-github-actions-deploy"

  # Trust policy: only runs on the main branch of this exact repo (immutable owner/repo IDs)
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Federated = aws_iam_openid_connect_provider.github_actions.arn
        }
        Action = "sts:AssumeRoleWithWebIdentity"
        Condition = {
          StringEquals = {
            "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com"
            "token.actions.githubusercontent.com:sub" = "${var.github_sub}:ref:refs/heads/main"
          }
        }
      }
    ]
  })

  permissions_boundary = local.permissions_boundary_arn

  tags = {
    Name = "${var.project}-github-actions-deploy"
  }
}

resource "aws_iam_role_policy_attachment" "deploy_state" {
  role       = aws_iam_role.github_actions_deploy.name
  policy_arn = aws_iam_policy.terraform_state.arn
}

resource "aws_iam_role_policy_attachment" "deploy_state_write" {
  role       = aws_iam_role.github_actions_deploy.name
  policy_arn = aws_iam_policy.terraform_state_write.arn
}

resource "aws_iam_role_policy_attachment" "deploy_compute_network" {
  role       = aws_iam_role.github_actions_deploy.name
  policy_arn = aws_iam_policy.deploy_compute_network.arn
}

resource "aws_iam_role_policy_attachment" "deploy_data" {
  role       = aws_iam_role.github_actions_deploy.name
  policy_arn = aws_iam_policy.deploy_data.arn
}

resource "aws_iam_role_policy_attachment" "deploy_iam" {
  role       = aws_iam_role.github_actions_deploy.name
  policy_arn = aws_iam_policy.deploy_iam.arn
}

resource "aws_iam_role_policy_attachment" "deploy_security_ops" {
  role       = aws_iam_role.github_actions_deploy.name
  policy_arn = aws_iam_policy.deploy_security_ops.arn
}
