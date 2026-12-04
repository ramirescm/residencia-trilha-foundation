# Reservado para o opcional 1: parametrizar a infraestrutura com variables.
# No roteiro principal, use os valores literais indicados em cada snippet.
variable "aws_account" {
  description = "Conta AWS do laboratório."
  type        = string
  default     = "123456789012"
}

variable "aws_profile" {
  description = "Profile do AWS CLI usado pelo provider."
  type        = string
  default     = "seu-profile-aws"
}

variable "aws_region" {
  description = "Região AWS do laboratório."
  type        = string
  default     = "us-east-1"
}

variable "state_bucket_name" {
  description = "Nome do bucket S3 que guarda o state remoto."
  type        = string
  default     = "seu-bucket-de-state"
}
