# Authorizer Cognito: valida o ID token enviado pela SPA no header Authorization.
# Os claims chegam às Lambdas em requestContext.authorizer.claims.

resource "aws_api_gateway_authorizer" "cognito" {
  name            = "${local.name_prefix}-cognito"
  rest_api_id     = aws_api_gateway_rest_api.marketplace.id
  type            = "COGNITO_USER_POOLS"
  provider_arns   = [aws_cognito_user_pool.marketplace.arn]
  identity_source = "method.request.header.Authorization"
}
