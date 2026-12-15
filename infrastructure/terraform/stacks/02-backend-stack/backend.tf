# State remoto próprio da stack 02, no bucket criado pela stack 00.
# A chave é exclusiva desta stack: não reutiliza nem migra o state da 01.
# Configurar apenas o provider não autentica o backend: o profile vem repetido aqui.
#
# Configuração parcial (ADR-006, D2): o backend não aceita var.*, e bucket e
# conta não são versionados. Eles ficam em backend.s3.tfbackend, ignorado pelo
# Git; o formato está em backend.s3.tfbackend.example. Inicialize com:
#
#   terraform init -reconfigure -backend-config=backend.s3.tfbackend

terraform {
  backend "s3" {
    key     = "residencia-foundation/02-backend-stack.tfstate"
    region  = "us-east-1"
    profile = "residencia-terraform-backend"

    encrypt      = true
    use_lockfile = true
  }
}
