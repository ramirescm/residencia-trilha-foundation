# Preencha versions.tf pelo roteiro da stack 01 no Residência App.
# Um único provider AWS, na mesma conta da stack 00, em us-east-1.
# Não há aliases nem configuração de DNS em outra conta.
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
