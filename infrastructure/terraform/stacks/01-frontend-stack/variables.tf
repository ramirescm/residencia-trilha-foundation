# Reservado para o opcional 1: parametrizar a infraestrutura com variables.
# No roteiro principal, use os valores literais indicados em cada snippet.
variable "aws_account" {
  description = "Conta AWS do laboratório."
  type        = string
  default     = "00000000000"
}

variable "aws_profile" {
  description = "Perfil AWS do laboratório."
  type        = string
  default     = "aws_residencia"
}

variable "aws_region" {
  description = "Região AWS do laboratório."
  type        = string
  default     = "us-east-1"
}

variable "frontend_bucket_name" {
  description = "Nome do bucket S3 para o frontend."
  type        = string
  default     = "residencia-foundation-frontend-bucket"
}

variable "route53_zone_name" {
  description = "Nome da zona Route53 para o frontend."
  type        = string
  default     = "lab.acme-industry.com"
}

variable "frontend_domain_name" {
  description = "Nome do domínio customizado para o frontend."
  type        = string
  default     = "www.lab.acme-industry.com"
}

variable "cloudfront_oac_name" {
  description = "Nome do Origin Access Control (OAC) para o CloudFront."
  type        = string
  default     = "frontend"
}
