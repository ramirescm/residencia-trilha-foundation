# Backend S3 com configuração parcial: bucket, região, profile e conta
# ficam em backend.tfbackend (ignorado pelo git). Use o modelo
# backend.tfbackend.example e rode:
#   terraform init -backend-config=backend.tfbackend
# O bucket e a região vêm dos outputs da 00-remote-backend-stack já aplicada.
terraform {
  backend "s3" {
    key = "residencia-foundation-state-bucket/01-frontend-stack.tfstate"

    encrypt      = true
    use_lockfile = true
  }
}
