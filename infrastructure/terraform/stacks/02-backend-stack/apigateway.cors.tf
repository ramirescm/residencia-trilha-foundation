# Preflight CORS: OPTIONS sem authorizer, integração MOCK, em cada recurso com
# métodos. As respostas reais vêm das Lambdas proxy, que já devolvem
# Access-Control-Allow-Origin a partir de ALLOWED_ORIGIN.

resource "aws_api_gateway_method" "cors" {
  for_each = local.cors_allowed_methods

  rest_api_id   = aws_api_gateway_rest_api.marketplace.id
  resource_id   = local.api_resource_ids[each.key]
  http_method   = "OPTIONS"
  authorization = "NONE"
}

resource "aws_api_gateway_integration" "cors" {
  for_each = local.cors_allowed_methods

  rest_api_id = aws_api_gateway_rest_api.marketplace.id
  resource_id = aws_api_gateway_method.cors[each.key].resource_id
  http_method = aws_api_gateway_method.cors[each.key].http_method
  type        = "MOCK"

  request_templates = {
    "application/json" = jsonencode({ statusCode = 200 })
  }
}

resource "aws_api_gateway_method_response" "cors" {
  for_each = local.cors_allowed_methods

  rest_api_id = aws_api_gateway_rest_api.marketplace.id
  resource_id = aws_api_gateway_method.cors[each.key].resource_id
  http_method = aws_api_gateway_method.cors[each.key].http_method
  status_code = "200"

  response_models = {
    "application/json" = "Empty"
  }

  response_parameters = {
    "method.response.header.Access-Control-Allow-Headers" = true
    "method.response.header.Access-Control-Allow-Methods" = true
    "method.response.header.Access-Control-Allow-Origin"  = true
  }
}

resource "aws_api_gateway_integration_response" "cors" {
  for_each = local.cors_allowed_methods

  rest_api_id = aws_api_gateway_rest_api.marketplace.id
  resource_id = aws_api_gateway_method.cors[each.key].resource_id
  http_method = aws_api_gateway_method.cors[each.key].http_method
  status_code = aws_api_gateway_method_response.cors[each.key].status_code

  response_parameters = {
    "method.response.header.Access-Control-Allow-Headers" = "'${local.cors_allowed_headers}'"
    "method.response.header.Access-Control-Allow-Methods" = "'${each.value}'"
    "method.response.header.Access-Control-Allow-Origin"  = "'${var.allowed_origin}'"
  }

  depends_on = [aws_api_gateway_integration.cors]
}

# Erros gerados pelo próprio API Gateway (por exemplo, 401 do authorizer) também
# levam os headers CORS, para o navegador expor a resposta ao frontend.
resource "aws_api_gateway_gateway_response" "cors" {
  for_each = toset(["DEFAULT_4XX", "DEFAULT_5XX"])

  rest_api_id   = aws_api_gateway_rest_api.marketplace.id
  response_type = each.key

  response_parameters = {
    "gatewayresponse.header.Access-Control-Allow-Origin"  = "'${var.allowed_origin}'"
    "gatewayresponse.header.Access-Control-Allow-Headers" = "'${local.cors_allowed_headers}'"
  }

  # Template padrão que o API Gateway aplica; declarado para evitar drift.
  response_templates = {
    "application/json" = "{\"message\":$context.error.messageString}"
  }
}
