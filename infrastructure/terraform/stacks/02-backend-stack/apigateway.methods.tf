# As sete operações de negócio, todas protegidas pelo authorizer Cognito e
# integradas por Lambda proxy (AWS_PROXY). O contrato está em local.api_operations.

resource "aws_api_gateway_method" "operation" {
  for_each = local.api_operations

  rest_api_id   = aws_api_gateway_rest_api.marketplace.id
  resource_id   = local.api_resource_ids[each.value.resource]
  http_method   = each.value.method
  authorization = "COGNITO_USER_POOLS"
  authorizer_id = aws_api_gateway_authorizer.cognito.id
}

resource "aws_api_gateway_integration" "operation" {
  for_each = local.api_operations

  rest_api_id             = aws_api_gateway_rest_api.marketplace.id
  resource_id             = aws_api_gateway_method.operation[each.key].resource_id
  http_method             = aws_api_gateway_method.operation[each.key].http_method
  integration_http_method = "POST"
  type                    = "AWS_PROXY"
  uri                     = aws_lambda_function.backend[each.value.function].invoke_arn
}
