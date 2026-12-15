# Uma permissão por operação: o API Gateway só invoca a função a partir do
# método e da rota correspondentes (qualquer stage).

resource "aws_lambda_permission" "api_gateway" {
  for_each = local.api_operations

  statement_id  = "allow-apigateway-${replace(each.key, "_", "-")}"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.backend[each.value.function].function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_api_gateway_rest_api.marketplace.execution_arn}/*/${each.value.method}/${each.value.source_path}"
}
