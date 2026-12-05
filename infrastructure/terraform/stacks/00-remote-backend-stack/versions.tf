# Preencha pelo primeiro passo da stack 00 no Residência App.
# Declare as versões e um único provider AWS para a conta do laboratório.
# O roteiro usa us-east-1 e valores literais com placeholders para substituir.

terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

# Configure the AWS Provider
provider "aws" {
  region              = var.aws_region
  profile             = var.aws_profile
  allowed_account_ids = [var.aws_account]
}
