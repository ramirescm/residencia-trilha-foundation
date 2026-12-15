# Versões e provider da stack 02 (backend serverless da Sprint 2).
# Um único provider AWS, na mesma conta e região das stacks 00 e 01.
# O profile assume a role ResidenciaBackendTerraformProvisioner.

terraform {
  # use_lockfile no backend S3 exige Terraform 1.10 ou superior.
  required_version = ">= 1.10.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

provider "aws" {
  region              = var.aws_region
  profile             = var.aws_profile
  allowed_account_ids = [var.aws_account]

  default_tags {
    tags = {
      Project   = "residencia-foundation"
      Sprint    = "06"
      Stack     = "02-backend-stack"
      ManagedBy = "terraform"
    }
  }
}
