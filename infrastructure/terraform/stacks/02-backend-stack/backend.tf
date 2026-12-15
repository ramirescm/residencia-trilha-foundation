# State remoto próprio da stack 02, no bucket criado pela stack 00.
# A chave é exclusiva desta stack: não reutiliza nem migra o state da 01.
# O backend não aceita var.*, por isso os valores são literais.
# Configurar apenas o provider não autentica o backend: o profile vem repetido aqui.

terraform {
  backend "s3" {
    bucket              = "residencia-foundation-state-bucket"
    key                 = "residencia-foundation/02-backend-stack.tfstate"
    region              = "us-east-1"
    profile             = "residencia-terraform-backend"
    allowed_account_ids = ["000000000000"]

    encrypt      = true
    use_lockfile = true
  }
}
