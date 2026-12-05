# =============================================================================
# Shared Policy: Terraform State Access (both roles need this)
# =============================================================================

data "aws_iam_policy_document" "terraform_state" {
  statement {
    sid       = "S3BucketList"
    effect    = "Allow"
    actions   = ["s3:ListBucket"]
    resources = ["arn:aws:s3:::${local.state_bucket}"]
  }

  # Main stack state + S3 native lock file only (not the bootstrap or ci-oidc state)
  statement {
    sid     = "S3StateObjects"
    effect  = "Allow"
    actions = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
    resources = [
      "arn:aws:s3:::${local.state_bucket}/${local.state_key}",
      "arn:aws:s3:::${local.state_bucket}/${local.state_key}.tflock",
    ]
  }
}

resource "aws_iam_policy" "terraform_state" {
  name        = "${local.project}-terraform-state-access"
  description = "S3 access for Terraform remote state and lock file"
  policy      = data.aws_iam_policy_document.terraform_state.json

  tags = {
    Name = "${local.project}-terraform-state-access"
  }
}

# =============================================================================
# Plan Role: read-only access for terraform plan
# =============================================================================

data "aws_iam_policy_document" "plan_permissions" {
  # Read-only across services terraform plan needs to inspect
  statement {
    sid    = "ReadOnlyForPlan"
    effect = "Allow"
    actions = [
      "ec2:Describe*",
      "ecs:Describe*",
      "ecs:List*",
      "ecr:Describe*",
      "ecr:List*",
      "ecr:GetAuthorizationToken",
      "rds:Describe*",
      "rds:ListTagsForResource",
      "s3:Get*",
      "s3:ListBucket",
      "iam:Get*",
      "iam:List*",
      "secretsmanager:Describe*",
      "secretsmanager:GetResourcePolicy",
      "elasticloadbalancing:Describe*",
      "logs:Describe*",
      "logs:GetLogEvents",
      "logs:ListTagsForResource",
      "logs:ListTagsLogGroup",
      "cloudtrail:Describe*",
      "cloudtrail:GetTrailStatus",
      "cloudtrail:ListTags",
      "cloudtrail:GetEventSelectors",
      "cloudtrail:GetInsightSelectors",
      "guardduty:Get*",
      "guardduty:List*",
      "securityhub:Describe*",
      "securityhub:Get*",
      "lambda:Get*",
      "lambda:List*",
      "events:Describe*",
      "events:List*",
      "sns:Get*",
      "sns:List*",
      "route53:GetHostedZone",
      "route53:ListResourceRecordSets",
      "acm:Describe*",
      "acm:List*",
      "kms:Describe*",
      "kms:List*"
    ]
    resources = ["*"]
  }
}

resource "aws_iam_policy" "plan_permissions" {
  name        = "${local.project}-github-actions-plan-permissions"
  description = "Read-only permissions for terraform plan in PR workflows"
  policy      = data.aws_iam_policy_document.plan_permissions.json

  tags = {
    Name = "${local.project}-github-actions-plan-permissions"
  }
}

# =============================================================================
# Deploy Role: permissions grouped by function
# =============================================================================

# ------------------------------------------------------------
# Application (1/4): 
# Run and expose the app: ECR, ECS, VPC networking, ALB, DNS/TLS, app logs
# ------------------------------------------------------------
data "aws_iam_policy_document" "deploy_compute_network" {
  # ECR + ECS global (actions that don't support resource-level ARNs)
  statement {
    sid    = "ECRECSGlobal"
    effect = "Allow"
    actions = [
      "ecr:GetAuthorizationToken",
      "ecs:CreateCluster",
      "ecs:RegisterTaskDefinition",
      "ecs:DeregisterTaskDefinition",
      "ecs:DescribeTaskDefinition",
      "ecs:ListTaskDefinitions"
    ]
    resources = ["*"]
  }

  statement {
    sid    = "ECR"
    effect = "Allow"
    actions = [
      "ecr:PutImage", "ecr:BatchCheckLayerAvailability",
      "ecr:InitiateLayerUpload", "ecr:UploadLayerPart", "ecr:CompleteLayerUpload",
      "ecr:BatchGetImage", "ecr:GetDownloadUrlForLayer",
      "ecr:Describe*", "ecr:List*",
      "ecr:CreateRepository", "ecr:DeleteRepository",
      "ecr:TagResource", "ecr:PutLifecyclePolicy", "ecr:PutImageTagMutability"
    ]
    resources = [
      "arn:aws:ecr:${local.region}:${local.account_id}:repository/${local.project}-*"
    ]
  }

  # ECS: manage clusters, services, task definitions
  statement {
    sid     = "ECS"
    effect  = "Allow"
    actions = ["ecs:*"]
    resources = [
      "arn:aws:ecs:${local.region}:${local.account_id}:cluster/${local.project}-*",
      "arn:aws:ecs:${local.region}:${local.account_id}:service/${local.project}-*/*",
      "arn:aws:ecs:${local.region}:${local.account_id}:task-definition/${local.project}-*:*",
      "arn:aws:ecs:${local.region}:${local.account_id}:task/${local.project}-*/*"
    ]
  }

  # VPC + Networking
  statement {
    sid    = "Networking"
    effect = "Allow"
    actions = [
      "ec2:*Vpc*", "ec2:*Subnet*", "ec2:*RouteTable*", "ec2:*Route",
      "ec2:*InternetGateway*", "ec2:*NatGateway*", "ec2:*SecurityGroup*",
      "ec2:*Address*", "ec2:*NetworkAcl*", "ec2:*Tags*", "ec2:*FlowLog*",
      "ec2:Describe*", "ec2:AllocateAddress", "ec2:ReleaseAddress"
    ]
    resources = ["*"]
  }

  # ALB
  statement {
    sid    = "ALB"
    effect = "Allow"
    actions = [
      "elasticloadbalancing:*"
    ]
    resources = ["*"]
  }

  # Route 53
  statement {
    sid    = "Route53"
    effect = "Allow"
    actions = [
      "route53:ChangeResourceRecordSets", "route53:GetHostedZone",
      "route53:ListResourceRecordSets", "route53:GetChange",
      "route53:ListHostedZones"
    ]
    resources = ["*"]
  }

  # ACM
  statement {
    sid    = "ACM"
    effect = "Allow"
    actions = [
      "acm:RequestCertificate", "acm:DeleteCertificate",
      "acm:DescribeCertificate", "acm:ListCertificates",
      "acm:AddTagsToCertificate", "acm:ListTagsForCertificate"
    ]
    resources = ["*"]
  }

  # CloudWatch Logs
  statement {
    sid    = "CloudWatchLogs"
    effect = "Allow"
    actions = [
      "logs:CreateLogGroup", "logs:DeleteLogGroup",
      "logs:PutRetentionPolicy", "logs:TagResource",
      "logs:ListTagsLogGroup", "logs:ListTagsForResource"
    ]
    resources = [
      "arn:aws:logs:${local.region}:${local.account_id}:log-group:*${local.project}*",
      "arn:aws:logs:${local.region}:${local.account_id}:log-group:*${local.project}*:*"
    ]
  }

  statement {
    sid       = "CloudWatchLogsDescribe"
    effect    = "Allow"
    actions   = ["logs:Describe*"]
    resources = ["*"]
  }
}

resource "aws_iam_policy" "deploy_compute_network" {
  name        = "${local.project}-github-actions-deploy-compute-network"
  description = "Run and expose the app"
  policy      = data.aws_iam_policy_document.deploy_compute_network.json

  tags = {
    Name = "${local.project}-github-actions-deploy-compute-network"
  }
}

# ------------------------------------------------------------
# Database/Secrets (2/4): 
# RDS, Secrets Manager, KMS (read-only)
# ------------------------------------------------------------
data "aws_iam_policy_document" "deploy_data" {
  # RDS
  statement {
    sid     = "RDS"
    effect  = "Allow"
    actions = ["rds:*"]
    resources = [
      "arn:aws:rds:${local.region}:${local.account_id}:db:${local.project}-*",
      "arn:aws:rds:${local.region}:${local.account_id}:subgrp:${local.project}-*",
      "arn:aws:rds:${local.region}:${local.account_id}:pg:${local.project}-*"
    ]
  }

  statement {
    sid       = "RDSDescribe"
    effect    = "Allow"
    actions   = ["rds:Describe*"]
    resources = ["*"]
  }

  # Secrets Manager
  statement {
    sid    = "SecretsManager"
    effect = "Allow"
    actions = [
      "secretsmanager:CreateSecret", "secretsmanager:DeleteSecret",
      "secretsmanager:Describe*", "secretsmanager:GetSecretValue",
      "secretsmanager:PutSecretValue", "secretsmanager:TagResource",
      "secretsmanager:GetResourcePolicy", "secretsmanager:PutResourcePolicy"
    ]
    resources = [
      "arn:aws:secretsmanager:${local.region}:${local.account_id}:secret:${local.project}-*",
      "arn:aws:secretsmanager:${local.region}:${local.account_id}:secret:${local.project}/*",
      "arn:aws:secretsmanager:${local.region}:${local.account_id}:secret:rds!*"
    ]
  }

  # KMS
  statement {
    sid       = "KMS"
    effect    = "Allow"
    actions   = ["kms:Describe*", "kms:List*", "kms:GetKeyPolicy"]
    resources = ["*"]
  }
}

resource "aws_iam_policy" "deploy_data" {
  name        = "${local.project}-github-actions-deploy-data"
  description = "Database and secrets"
  policy      = data.aws_iam_policy_document.deploy_data.json

  tags = {
    Name = "${local.project}-github-actions-deploy-data"
  }
}

# ------------------------------------------------------------
# Identity (3/4): 
# IAM for project roles/policies (ECS task + Lambda roles). 
# ------------------------------------------------------------
data "aws_iam_policy_document" "deploy_iam" {
  # IAM: create roles and policies for ECS tasks, Lambda
  statement {
    sid    = "IAMRoles"
    effect = "Allow"
    actions = [
      "iam:CreateRole", "iam:DeleteRole", "iam:UpdateRole",
      "iam:GetRole", "iam:ListRolePolicies", "iam:ListAttachedRolePolicies",
      "iam:AttachRolePolicy", "iam:DetachRolePolicy",
      "iam:PutRolePolicy", "iam:DeleteRolePolicy", "iam:GetRolePolicy",
      "iam:TagRole", "iam:UntagRole",
      "iam:PassRole",
      "iam:CreatePolicy", "iam:DeletePolicy", "iam:GetPolicy",
      "iam:GetPolicyVersion", "iam:ListPolicyVersions", "iam:CreatePolicyVersion",
      "iam:DeletePolicyVersion", "iam:TagPolicy",
      "iam:ListInstanceProfilesForRole"
    ]
    resources = [
      "arn:aws:iam::${local.account_id}:role/${local.project}-*",
      "arn:aws:iam::${local.account_id}:policy/${local.project}-*"
    ]
  }
}

resource "aws_iam_policy" "deploy_iam" {
  name        = "${local.project}-github-actions-deploy-iam"
  description = "IAM for project roles/policies (ECS task + Lambda roles). Most sensitive; isolated for review"
  policy      = data.aws_iam_policy_document.deploy_iam.json

  tags = {
    Name = "${local.project}-github-actions-deploy-iam"
  }
}

# ------------------------------------------------------------
# Detection/Remediation (4/4): 
# CloudTrail (+ log bucket), GuardDuty, Security Hub, Lambda, EventBridge, SNS
# ------------------------------------------------------------
data "aws_iam_policy_document" "deploy_security_ops" {
  # CloudTrail
  statement {
    sid    = "CloudTrail"
    effect = "Allow"
    actions = [
      "cloudtrail:*"
    ]
    resources = ["*"]
  }

  # S3 for CloudTrail logs bucket
  statement {
    sid     = "S3CloudTrail"
    effect  = "Allow"
    actions = ["s3:*"]
    resources = [
      "arn:aws:s3:::${local.project}-*",
      "arn:aws:s3:::${local.project}-*/*"
    ]
  }

  # GuardDuty
  statement {
    sid    = "GuardDuty"
    effect = "Allow"
    actions = [
      "guardduty:CreateDetector", "guardduty:DeleteDetector",
      "guardduty:UpdateDetector", "guardduty:Get*",
      "guardduty:List*", "guardduty:UpdateDetectorFeatures",
      "guardduty:TagResource"
    ]
    resources = ["*"]
  }

  # Security Hub
  statement {
    sid    = "SecurityHub"
    effect = "Allow"
    actions = [
      "securityhub:EnableSecurityHub", "securityhub:DisableSecurityHub",
      "securityhub:Describe*", "securityhub:Get*",
      "securityhub:UpdateSecurityHubConfiguration",
      "securityhub:BatchEnableStandards", "securityhub:BatchDisableStandards"
    ]
    resources = ["*"]
  }

  # Lambda
  statement {
    sid    = "Lambda"
    effect = "Allow"
    actions = [
      "lambda:*"
    ]
    resources = [
      "arn:aws:lambda:${local.region}:${local.account_id}:function:${local.project}-*"
    ]
  }

  # EventBridge
  statement {
    sid    = "EventBridge"
    effect = "Allow"
    actions = [
      "events:PutRule", "events:DeleteRule",
      "events:PutTargets", "events:RemoveTargets",
      "events:Describe*", "events:List*",
      "events:TagResource"
    ]
    resources = [
      "arn:aws:events:${local.region}:${local.account_id}:rule/${local.project}-*"
    ]
  }

  # SNS
  statement {
    sid    = "SNS"
    effect = "Allow"
    actions = [
      "sns:CreateTopic", "sns:DeleteTopic",
      "sns:Subscribe", "sns:Unsubscribe",
      "sns:Get*", "sns:List*", "sns:SetTopicAttributes",
      "sns:TagResource"
    ]
    resources = [
      "arn:aws:sns:${local.region}:${local.account_id}:${local.project}-*"
    ]
  }
}

resource "aws_iam_policy" "deploy_security_ops" {
  name        = "${local.project}-github-actions-deploy-security-ops"
  description = "Detection + remediation tooling"
  policy      = data.aws_iam_policy_document.deploy_security_ops.json

  tags = {
    Name = "${local.project}-github-actions-deploy-security-ops"
  }
}
