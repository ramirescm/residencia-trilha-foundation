# Parâmetros do ambiente da stack 02.
# aws_account, allowed_origin e images_bucket_name não têm default: informe-os em
# terraform.tfvars (ignorado pelo Git), a partir de terraform.tfvars.example.

variable "aws_account" {
  description = "Conta AWS do laboratório."
  type        = string
  nullable    = false

  validation {
    condition     = can(regex("^[0-9]{12}$", var.aws_account))
    error_message = "Informe o ID da conta AWS com 12 dígitos."
  }
}

variable "aws_profile" {
  description = "Profile do AWS CLI que assume a role de provisionamento do backend."
  type        = string
  default     = "residencia-terraform-backend"
  nullable    = false
}

variable "aws_region" {
  description = "Região AWS do laboratório."
  type        = string
  default     = "us-east-1"
  nullable    = false
}

variable "allowed_origin" {
  description = "Origem HTTPS do frontend (stack 01) autorizada no CORS da API, das Lambdas e do bucket de imagens."
  type        = string
  nullable    = false

  validation {
    condition     = can(regex("^https://[a-z0-9.-]+$", var.allowed_origin))
    error_message = "Use apenas esquema e host, por exemplo https://www.exemplo.com.br, sem barra final."
  }
}

variable "images_bucket_name" {
  description = "Nome do bucket de imagens autorizado na policy ResidenciaSprint06 (valor de <YOUR_IMAGES_BUCKET>)."
  type        = string
  nullable    = false

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9.-]{1,61}[a-z0-9]$", var.images_bucket_name))
    error_message = "Informe um nome de bucket S3 válido, em minúsculas."
  }
}

variable "log_retention_days" {
  description = "Retenção, em dias, dos log groups das Lambdas."
  type        = number
  default     = 14
  nullable    = false
}
