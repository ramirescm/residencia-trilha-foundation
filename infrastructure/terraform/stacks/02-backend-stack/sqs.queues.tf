# Eventos OrderCreated publicados pela order-api e consumidos pelo processor.
# Após 3 recebimentos sem sucesso, a mensagem vai para a DLQ (retida por 14 dias).
# O visibility timeout (90 s) cobre 6x o timeout do processor (15 s).

resource "aws_sqs_queue" "order_events_dlq" {
  name                      = "${local.name_prefix}-order-events-dlq"
  message_retention_seconds = 1209600
}

resource "aws_sqs_queue" "order_events" {
  name                       = "${local.name_prefix}-order-events"
  visibility_timeout_seconds = 90

  # maxReceiveCount = 3 preserva a Sprint 2. A AWS recomenda pelo menos 5 com
  # event source mapping do Lambda; avalie antes de mudar o comportamento.
  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.order_events_dlq.arn
    maxReceiveCount     = 3
  })
}

# Só a fila de pedidos pode usar esta DLQ. Recurso separado para evitar ciclo
# entre redrive_policy (fila -> DLQ) e redrive_allow_policy (DLQ -> fila).
resource "aws_sqs_queue_redrive_allow_policy" "order_events_dlq" {
  queue_url = aws_sqs_queue.order_events_dlq.id

  redrive_allow_policy = jsonencode({
    redrivePermission = "byQueue"
    sourceQueueArns   = [aws_sqs_queue.order_events.arn]
  })
}
