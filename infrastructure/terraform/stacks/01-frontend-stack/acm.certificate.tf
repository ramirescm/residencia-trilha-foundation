# Implemente aws_acm_certificate.frontend conforme o roteiro.
# Use o provider AWS padrão em us-east-1, sem aliases.
# Preencha <YOUR_DOMAIN> com um subdomínio novo da zona do laboratório.
resource "aws_acm_certificate" "frontend" {
  domain_name       = var.frontend_domain_name
  validation_method = "DNS"

  lifecycle {
    create_before_destroy = true // mudar para false depois que estiver ok
  }
}
