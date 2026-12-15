# Cadastro, confirmação por e-mail e login da SPA (SRP).
# O ID token emitido aqui é validado pelo authorizer da API.

resource "aws_cognito_user_pool" "marketplace" {
  name = "${local.name_prefix}-users"

  username_attributes      = ["email"]
  auto_verified_attributes = ["email"]

  # Usuários não são recuperáveis: bloqueia a exclusão no serviço e no Terraform
  # (ADR-006, D6). A limpeza do laboratório segue o procedimento do ADR, §10.
  deletion_protection = "ACTIVE"

  password_policy {
    minimum_length    = 8
    require_lowercase = true
    require_numbers   = true
    require_symbols   = false
    require_uppercase = true
  }

  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_cognito_user_pool_client" "web" {
  name         = "${local.name_prefix}-web"
  user_pool_id = aws_cognito_user_pool.marketplace.id

  generate_secret               = false
  explicit_auth_flows           = ["ALLOW_USER_SRP_AUTH", "ALLOW_REFRESH_TOKEN_AUTH"]
  prevent_user_existence_errors = "ENABLED"
}
