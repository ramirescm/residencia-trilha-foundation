# Deployment e stage prod. O hash em triggers recria o deployment quando o
# contrato, o CORS, o authorizer ou as integrações mudam.

resource "aws_api_gateway_deployment" "marketplace" {
  rest_api_id = aws_api_gateway_rest_api.marketplace.id

  triggers = {
    redeployment = sha1(jsonencode({
      operations        = local.api_operations
      cors_methods      = local.cors_allowed_methods
      cors_headers      = local.cors_allowed_headers
      allowed_origin    = var.allowed_origin
      resources         = local.api_resource_ids
      authorizer        = [aws_api_gateway_authorizer.cognito.id, aws_cognito_user_pool.marketplace.arn]
      methods           = { for key, method in aws_api_gateway_method.operation : key => method.id }
      integrations      = { for key, integration in aws_api_gateway_integration.operation : key => integration.uri }
      cors_preflight    = { for key, response in aws_api_gateway_integration_response.cors : key => response.id }
      gateway_responses = { for key, response in aws_api_gateway_gateway_response.cors : key => response.id }
    }))
  }

  depends_on = [
    aws_api_gateway_integration.operation,
    aws_api_gateway_integration_response.cors,
    aws_api_gateway_gateway_response.cors,
  ]

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_api_gateway_stage" "prod" {
  rest_api_id          = aws_api_gateway_rest_api.marketplace.id
  deployment_id        = aws_api_gateway_deployment.marketplace.id
  stage_name           = "prod"
  xray_tracing_enabled = true
}
