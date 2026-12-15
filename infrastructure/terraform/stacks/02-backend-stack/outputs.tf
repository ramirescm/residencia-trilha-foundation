# Valores para configurar o frontend (VITE_*) e conferir o ambiente.

output "api_url" {
  description = "URL base da API (VITE_API_URL)."
  value       = aws_api_gateway_stage.prod.invoke_url
}

output "cognito_user_pool_id" {
  description = "ID do user pool (VITE_COGNITO_USER_POOL_ID)."
  value       = aws_cognito_user_pool.marketplace.id
}

output "cognito_user_pool_client_id" {
  description = "ID do app client web (VITE_COGNITO_CLIENT_ID)."
  value       = aws_cognito_user_pool_client.web.id
}

output "marketplace_dynamodb_table_name" {
  description = "Tabela do catálogo e dos pedidos."
  value       = aws_dynamodb_table.marketplace.name
}

output "images_s3_bucket_id" {
  description = "Bucket privado das imagens de produto."
  value       = aws_s3_bucket.images.id
}

output "order_events_sqs_queue_url" {
  description = "Fila de eventos de pedido."
  value       = aws_sqs_queue.order_events.url
}

output "order_events_dlq_sqs_queue_url" {
  description = "Dead-letter queue dos eventos de pedido."
  value       = aws_sqs_queue.order_events_dlq.url
}

output "lambda_function_names" {
  description = "Nomes das Lambdas, para a pipeline de backend."
  value       = { for key, function in aws_lambda_function.backend : key => function.function_name }
}
