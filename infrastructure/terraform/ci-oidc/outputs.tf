output "oidc_provider_arn" {
  description = "GitHub Actions OIDC identity provider"
  value       = aws_iam_openid_connect_provider.github_actions.arn
}

output "plan_role_arn" {
  description = "Read-only role assumed by pull request workflows"
  value       = aws_iam_role.github_actions_plan.arn
}

output "deploy_role_arn" {
  description = "Provisioning role assumed by workflows on main"
  value       = aws_iam_role.github_actions_deploy.arn
}

output "permissions_boundary_arn" {
  description = "Boundary attached to the deploy role and every role it creates"
  value       = aws_iam_policy.deploy_permissions_boundary.arn
}
