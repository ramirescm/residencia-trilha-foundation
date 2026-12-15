# SQS -> order-processor. Falhas parciais devolvem apenas as mensagens com erro;
# após maxReceiveCount elas seguem para a DLQ.

resource "aws_lambda_event_source_mapping" "order_processor" {
  event_source_arn        = aws_sqs_queue.order_events.arn
  function_name           = aws_lambda_function.backend["order_processor"].arn
  batch_size              = 10
  function_response_types = ["ReportBatchItemFailures"]

  # Na criação, o serviço Lambda valida a trust da role e o acesso dela à fila.
  # A dependência explícita garante que trust e policy já estejam aplicadas.
  depends_on = [
    aws_iam_role.lambda,
    aws_iam_role_policy.lambda,
  ]
}
