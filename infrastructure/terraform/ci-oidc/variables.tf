variable "region" {
  description = "AWS region for the CI/CD identity resources"
  type        = string
}

variable "account_id" {
  description = "AWS account ID this stack is allowed to deploy into"
  type        = string

  validation {
    condition     = can(regex("^[0-9]{12}$", var.account_id))
    error_message = "account_id must be a 12-digit AWS account ID."
  }
}

variable "project" {
  description = "Resource name prefix; the deploy role is scoped to resources starting with it"
  type        = string
}

variable "github_sub" {
  description = "GitHub OIDC subject prefix using immutable IDs: repo:<owner>@<owner_id>/<repo>@<repo_id>"
  type        = string

  validation {
    condition     = can(regex("^repo:[^@/]+@[0-9]+/[^@/]+@[0-9]+$", var.github_sub))
    error_message = "github_sub must use the immutable format repo:<owner>@<owner_id>/<repo>@<repo_id>."
  }
}

variable "state_bucket" {
  description = "S3 bucket holding Terraform state (created by bootstrap/)"
  type        = string
}

variable "state_key" {
  description = "State object key for the main stack that CI plans and applies"
  type        = string
}

variable "route53_zone_id" {
  description = "Hosted zone the deploy role may manage records in"
  type        = string
}
