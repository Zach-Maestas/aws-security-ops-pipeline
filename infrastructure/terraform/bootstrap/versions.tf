terraform {
  required_version = ">= 1.11.0"

  backend "s3" {
    bucket       = "aws-security-ops-pipeline-tfstate"
    key          = "bootstrap/terraform.tfstate"
    region       = "us-east-1"
    encrypt      = true
    use_lockfile = true
  }

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}
