# =============================================================================
# Terraform State Access
# Shared (plan + deploy): read state, manage the lock file
# Deploy only: write state
# =============================================================================

data "aws_iam_policy_document" "terraform_state" {
  statement {
    sid       = "S3BucketList"
    effect    = "Allow"
    actions   = ["s3:ListBucket"]
    resources = ["arn:aws:s3:::${var.state_bucket}"]
  }

  statement {
    sid     = "ReadState"
    effect  = "Allow"
    actions = ["s3:GetObject"]
    resources = [
      "arn:aws:s3:::${var.state_bucket}/${var.state_key}",
      "arn:aws:s3:::${var.state_bucket}/${var.state_key}.tflock",
    ]
  }

  statement {
    sid       = "ManageLockFile"
    effect    = "Allow"
    actions   = ["s3:PutObject", "s3:DeleteObject"]
    resources = ["arn:aws:s3:::${var.state_bucket}/${var.state_key}.tflock"]
  }
}


resource "aws_iam_policy" "terraform_state" {
  name        = "${var.project}-terraform-state-access"
  description = "S3 access for Terraform remote state and lock file"
  policy      = data.aws_iam_policy_document.terraform_state.json

  tags = {
    Name = "${var.project}-terraform-state-access"
  }
}

# Deploy role only: write state (apply)
data "aws_iam_policy_document" "terraform_state_write" {
  statement {
    sid       = "WriteState"
    effect    = "Allow"
    actions   = ["s3:PutObject"]
    resources = ["arn:aws:s3:::${var.state_bucket}/${var.state_key}"]
  }
}

resource "aws_iam_policy" "terraform_state_write" {
  name        = "${var.project}-github-actions-deploy-state-write"
  description = "S3 access for writing to Terraform state"
  policy      = data.aws_iam_policy_document.terraform_state_write.json

  tags = {
    Name = "${var.project}-github-actions-deploy-state-write"
  }
}

# =============================================================================
# Plan Role: read-only access for terraform plan
# =============================================================================

data "aws_iam_policy_document" "plan_permissions" {
  # Configuration reads across services terraform plan inspects
  # (most Describe/List actions don't support resource-level permissions)
  statement {
    sid    = "ReadOnlyConfig"
    effect = "Allow"
    actions = [
      "ec2:Describe*",
      "ecs:Describe*", "ecs:List*",
      "ecr:Describe*", "ecr:List*", "ecr:GetAuthorizationToken",
      "rds:Describe*", "rds:ListTagsForResource",
      "iam:Get*", "iam:List*",
      "secretsmanager:Describe*", "secretsmanager:GetResourcePolicy",
      "elasticloadbalancing:Describe*",
      "logs:Describe*", "logs:ListTagsForResource", "logs:ListTagsLogGroup",
      "cloudtrail:Describe*", "cloudtrail:GetTrailStatus", "cloudtrail:ListTags",
      "cloudtrail:GetEventSelectors", "cloudtrail:GetInsightSelectors",
      "guardduty:Get*", "guardduty:List*",
      "securityhub:Describe*", "securityhub:Get*",
      "lambda:List*",
      "events:Describe*", "events:List*",
      "sns:Get*", "sns:List*",
      "route53:GetHostedZone", "route53:ListResourceRecordSets",
      "acm:Describe*", "acm:List*",
      "kms:Describe*", "kms:List*"
    ]
    resources = ["*"]
  }

  # S3 bucket configuration, project buckets only
  statement {
    sid       = "S3ProjectBucketConfig"
    effect    = "Allow"
    actions   = ["s3:Get*", "s3:ListBucket"]
    resources = ["arn:aws:s3:::${var.project}-*"]
  }

  # Lambda configuration, project functions only (GetFunction exposes code and env vars)
  statement {
    sid       = "LambdaProjectFunctions"
    effect    = "Allow"
    actions   = ["lambda:Get*"]
    resources = ["arn:aws:lambda:${var.region}:${var.account_id}:function:${var.project}-*"]
  }

  # Plan never needs object contents ("*" in IAM also matches "/")
  statement {
    sid       = "DenyObjectReads"
    effect    = "Deny"
    actions   = ["s3:GetObject*"]
    resources = ["arn:aws:s3:::${var.project}-*/*"]
  }
}

resource "aws_iam_policy" "plan_permissions" {
  name        = "${var.project}-github-actions-plan-permissions"
  description = "Read-only permissions for terraform plan in PR workflows"
  policy      = data.aws_iam_policy_document.plan_permissions.json

  tags = {
    Name = "${var.project}-github-actions-plan-permissions"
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
      "arn:aws:ecr:${var.region}:${var.account_id}:repository/${var.project}-*"
    ]
  }

  # ECS: manage clusters, services, task definitions
  statement {
    sid     = "ECS"
    effect  = "Allow"
    actions = ["ecs:*"]
    resources = [
      "arn:aws:ecs:${var.region}:${var.account_id}:cluster/${var.project}-*",
      "arn:aws:ecs:${var.region}:${var.account_id}:service/${var.project}-*/*",
      "arn:aws:ecs:${var.region}:${var.account_id}:task-definition/${var.project}-*:*",
      "arn:aws:ecs:${var.region}:${var.account_id}:task/${var.project}-*/*"
    ]
  }

  # ECS: block shelling into containers 
  statement {
    sid       = "DenyECSExec"
    effect    = "Deny"
    actions   = ["ecs:ExecuteCommand"]
    resources = ["*"]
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

  # Route 53 Zone
  statement {
    sid    = "Route53Zone"
    effect = "Allow"
    actions = [
      "route53:ChangeResourceRecordSets",
      "route53:GetHostedZone",
      "route53:ListResourceRecordSets",
    ]
    resources = ["arn:aws:route53:::hostedzone/${var.route53_zone_id}"]
  }

  # Route 53 Global
  statement {
    sid       = "Route53Global"
    effect    = "Allow"
    actions   = ["route53:GetChange", "route53:ListHostedZones"]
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
      "arn:aws:logs:${var.region}:${var.account_id}:log-group:*${var.project}*",
      "arn:aws:logs:${var.region}:${var.account_id}:log-group:*${var.project}*:*"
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
  name        = "${var.project}-github-actions-deploy-compute-network"
  description = "Run and expose the app"
  policy      = data.aws_iam_policy_document.deploy_compute_network.json

  tags = {
    Name = "${var.project}-github-actions-deploy-compute-network"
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
      "arn:aws:rds:${var.region}:${var.account_id}:db:${var.project}-*",
      "arn:aws:rds:${var.region}:${var.account_id}:subgrp:${var.project}-*",
      "arn:aws:rds:${var.region}:${var.account_id}:pg:${var.project}-*"
    ]
  }

  statement {
    sid       = "RDSDescribe"
    effect    = "Allow"
    actions   = ["rds:Describe*"]
    resources = ["*"]
  }

  # Secrets Manager: project-owned secrets (app DB credentials)
  # GetSecretValue is needed because Terraform reads secret_version on refresh
  statement {
    sid    = "SecretsManagerProject"
    effect = "Allow"
    actions = [
      "secretsmanager:CreateSecret", "secretsmanager:DeleteSecret",
      "secretsmanager:Describe*", "secretsmanager:GetSecretValue",
      "secretsmanager:PutSecretValue", "secretsmanager:TagResource",
      "secretsmanager:GetResourcePolicy"
    ]
    resources = [
      "arn:aws:secretsmanager:${var.region}:${var.account_id}:secret:${var.project}-*",
      "arn:aws:secretsmanager:${var.region}:${var.account_id}:secret:${var.project}/*"
    ]
  }

  # RDS-managed master password: the deploy role only lets RDS create it.
  # It never reads it (only the db-init task's execution role does).
  statement {
    sid    = "SecretsManagerRDSManaged"
    effect = "Allow"
    actions = [
      "secretsmanager:CreateSecret", "secretsmanager:TagResource",
      "secretsmanager:DescribeSecret"
    ]
    resources = ["arn:aws:secretsmanager:${var.region}:${var.account_id}:secret:rds!*"]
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
  name        = "${var.project}-github-actions-deploy-data"
  description = "Database and secrets"
  policy      = data.aws_iam_policy_document.deploy_data.json

  tags = {
    Name = "${var.project}-github-actions-deploy-data"
  }
}

# ------------------------------------------------------------
# Identity (3/4): 
# IAM for project roles/policies (ECS task + Lambda roles). 
# ------------------------------------------------------------
data "aws_iam_policy_document" "deploy_iam" {
  # Manage project roles and policies (ECS task, Lambda, CloudTrail, flow log roles)
  statement {
    sid    = "IAMManageProjectRoles"
    effect = "Allow"
    actions = [
      "iam:CreateRole", "iam:DeleteRole", "iam:UpdateRole",
      "iam:GetRole", "iam:ListRolePolicies", "iam:ListAttachedRolePolicies",
      "iam:DetachRolePolicy",
      "iam:PutRolePolicy", "iam:DeleteRolePolicy", "iam:GetRolePolicy",
      "iam:TagRole", "iam:UntagRole",
      "iam:CreatePolicy", "iam:DeletePolicy", "iam:GetPolicy",
      "iam:GetPolicyVersion", "iam:ListPolicyVersions", "iam:CreatePolicyVersion",
      "iam:DeletePolicyVersion", "iam:TagPolicy",
      "iam:ListInstanceProfilesForRole"
    ]
    resources = [
      "arn:aws:iam::${var.account_id}:role/${var.project}-*",
      "arn:aws:iam::${var.account_id}:policy/${var.project}-*"
    ]
  }

  # Attach only project policies + the one AWS managed policy the stack uses
  statement {
    sid       = "IAMAttachApprovedPolicies"
    effect    = "Allow"
    actions   = ["iam:AttachRolePolicy"]
    resources = ["arn:aws:iam::${var.account_id}:role/${var.project}-*"]
    condition {
      test     = "ArnLike"
      variable = "iam:PolicyARN"
      values = [
        "arn:aws:iam::${var.account_id}:policy/${var.project}-*",
        "arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
      ]
    }
  }

  # Pass project roles only to the services that use them
  statement {
    sid       = "IAMPassRoleToServices"
    effect    = "Allow"
    actions   = ["iam:PassRole"]
    resources = ["arn:aws:iam::${var.account_id}:role/${var.project}-*"]
    condition {
      test     = "StringEquals"
      variable = "iam:PassedToService"
      values = [
        "ecs-tasks.amazonaws.com",
        "lambda.amazonaws.com",
        "cloudtrail.amazonaws.com",
        "vpc-flow-logs.amazonaws.com"
      ]
    }
  }
}

resource "aws_iam_policy" "deploy_iam" {
  name        = "${var.project}-github-actions-deploy-iam"
  description = "IAM for project roles/policies (ECS task + Lambda roles). Most sensitive; isolated for review"
  policy      = data.aws_iam_policy_document.deploy_iam.json

  tags = {
    Name = "${var.project}-github-actions-deploy-iam"
  }
}

# ------------------------------------------------------------
# Detection/Remediation (4/4): 
# CloudTrail (+ log bucket), GuardDuty, Security Hub, Lambda, EventBridge, SNS
# ------------------------------------------------------------
data "aws_iam_policy_document" "deploy_security_ops" {
  # CloudTrail: read any trail's config, manage only the project trail
  statement {
    sid       = "CloudTrailRead"
    effect    = "Allow"
    actions   = ["cloudtrail:Describe*", "cloudtrail:Get*", "cloudtrail:List*"]
    resources = ["*"]
  }

  statement {
    sid       = "CloudTrailProjectTrail"
    effect    = "Allow"
    actions   = ["cloudtrail:*"]
    resources = ["arn:aws:cloudtrail:${var.region}:${var.account_id}:trail/${var.project}-*"]
  }

  # S3: manage project bucket settings only, never the objects (CloudTrail logs)
  statement {
    sid    = "S3ProjectBucketConfig"
    effect = "Allow"
    actions = [
      "s3:CreateBucket", "s3:DeleteBucket",
      "s3:Get*", "s3:List*",
      "s3:PutBucket*", "s3:DeleteBucketPolicy"
    ]
    resources = ["arn:aws:s3:::${var.project}-*"]
  }

  # GuardDuty / Security Hub: enable and configure, but no disable actions
  statement {
    sid    = "GuardDuty"
    effect = "Allow"
    actions = [
      "guardduty:CreateDetector", "guardduty:UpdateDetector",
      "guardduty:UpdateDetectorFeatures", "guardduty:TagResource",
      "guardduty:Get*", "guardduty:List*"
    ]
    resources = ["*"]
  }

  statement {
    sid    = "SecurityHub"
    effect = "Allow"
    actions = [
      "securityhub:EnableSecurityHub", "securityhub:UpdateSecurityHubConfiguration",
      "securityhub:BatchEnableStandards",
      "securityhub:Describe*", "securityhub:Get*"
    ]
    resources = ["*"]
  }

  # Lambda (remediation functions)
  statement {
    sid       = "Lambda"
    effect    = "Allow"
    actions   = ["lambda:*"]
    resources = ["arn:aws:lambda:${var.region}:${var.account_id}:function:${var.project}-*"]
  }

  # EventBridge (rules that trigger remediation)
  statement {
    sid    = "EventBridge"
    effect = "Allow"
    actions = [
      "events:PutRule", "events:DeleteRule",
      "events:PutTargets", "events:RemoveTargets",
      "events:Describe*", "events:List*",
      "events:TagResource"
    ]
    resources = ["arn:aws:events:${var.region}:${var.account_id}:rule/${var.project}-*"]
  }

  # SNS (alerts)
  statement {
    sid    = "SNS"
    effect = "Allow"
    actions = [
      "sns:CreateTopic", "sns:DeleteTopic",
      "sns:Subscribe", "sns:Unsubscribe",
      "sns:Get*", "sns:List*", "sns:SetTopicAttributes",
      "sns:TagResource"
    ]
    resources = ["arn:aws:sns:${var.region}:${var.account_id}:${var.project}-*"]
  }

  # Never blind detection or touch audit logs, even on project resources
  statement {
    sid    = "DenyDisablingDetection"
    effect = "Deny"
    actions = [
      "cloudtrail:StopLogging", "cloudtrail:DeleteTrail",
      "guardduty:DeleteDetector",
      "securityhub:DisableSecurityHub", "securityhub:BatchDisableStandards"
    ]
    resources = ["*"]
  }

  statement {
    sid       = "DenyLogObjectAccess"
    effect    = "Deny"
    actions   = ["s3:GetObject*", "s3:DeleteObject*", "s3:PutObject*"]
    resources = ["arn:aws:s3:::${var.project}-*/*"]
  }
}

resource "aws_iam_policy" "deploy_security_ops" {
  name        = "${var.project}-github-actions-deploy-security-ops"
  description = "Detection + remediation tooling"
  policy      = data.aws_iam_policy_document.deploy_security_ops.json

  tags = {
    Name = "${var.project}-github-actions-deploy-security-ops"
  }
}
