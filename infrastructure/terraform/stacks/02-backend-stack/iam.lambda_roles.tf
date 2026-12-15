# Uma role de execução por Lambda, sob /residencia/runtime/ e com a
# permissions boundary obrigatória. A boundary é o teto; a policy inline de
# cada função concede apenas o que o código daquela função usa.

# Trust padrão de role de execução do Lambda, sem condições.
# Condições aws:SourceArn/aws:SourceAccount fazem o CreateEventSourceMapping
# falhar com "Please add Lambda as a Trusted Entity": a validação do serviço
# não envia esse contexto. O isolamento vem do PassRole restrito a estas roles
# e ao serviço Lambda, da boundary e das policies inline por função.
data "aws_iam_policy_document" "lambda_assume_role" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "lambda" {
  for_each = local.lambda_functions

  name                 = "${each.value.name}-role"
  path                 = local.runtime_role_path
  assume_role_policy   = data.aws_iam_policy_document.lambda_assume_role.json
  permissions_boundary = local.runtime_boundary_arn
}

# Catálogo: CRUD de produtos por Put/Get/Delete/Scan e URLs pré-assinadas das imagens.
data "aws_iam_policy_document" "catalog_api" {
  statement {
    sid       = "MarketplaceProducts"
    actions   = ["dynamodb:GetItem", "dynamodb:PutItem", "dynamodb:DeleteItem", "dynamodb:Scan"]
    resources = [aws_dynamodb_table.marketplace.arn]
  }

  statement {
    sid       = "ProductImages"
    actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
    resources = ["${aws_s3_bucket.images.arn}/*"]
  }

  statement {
    sid       = "OwnLogs"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["${aws_cloudwatch_log_group.lambda["catalog_api"].arn}:*"]
  }

  statement {
    sid       = "Tracing"
    actions   = ["xray:PutTraceSegments", "xray:PutTelemetryRecords"]
    resources = ["*"]
  }
}

# Pedidos: lê o produto, grava o pedido pending, lista pedidos e publica OrderCreated.
data "aws_iam_policy_document" "order_api" {
  statement {
    sid       = "MarketplaceOrders"
    actions   = ["dynamodb:GetItem", "dynamodb:PutItem", "dynamodb:Scan"]
    resources = [aws_dynamodb_table.marketplace.arn]
  }

  statement {
    sid       = "PublishOrderEvents"
    actions   = ["sqs:SendMessage"]
    resources = [aws_sqs_queue.order_events.arn]
  }

  statement {
    sid       = "OwnLogs"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["${aws_cloudwatch_log_group.lambda["order_api"].arn}:*"]
  }

  statement {
    sid       = "Tracing"
    actions   = ["xray:PutTraceSegments", "xray:PutTelemetryRecords"]
    resources = ["*"]
  }
}

# Processor: TransactWriteItems (Update do estoque + Put do pedido) e consumo da fila.
# TransactWriteItems não é uma ação IAM: a AWS avalia UpdateItem e PutItem.
data "aws_iam_policy_document" "order_processor" {
  statement {
    sid       = "ProcessOrders"
    actions   = ["dynamodb:GetItem", "dynamodb:PutItem", "dynamodb:UpdateItem"]
    resources = [aws_dynamodb_table.marketplace.arn]
  }

  statement {
    sid       = "ConsumeOrderEvents"
    actions   = ["sqs:ReceiveMessage", "sqs:DeleteMessage", "sqs:GetQueueAttributes", "sqs:ChangeMessageVisibility"]
    resources = [aws_sqs_queue.order_events.arn]
  }

  statement {
    sid       = "OwnLogs"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["${aws_cloudwatch_log_group.lambda["order_processor"].arn}:*"]
  }

  statement {
    sid       = "Tracing"
    actions   = ["xray:PutTraceSegments", "xray:PutTelemetryRecords"]
    resources = ["*"]
  }
}

resource "aws_iam_role_policy" "lambda" {
  for_each = {
    catalog_api     = data.aws_iam_policy_document.catalog_api.json
    order_api       = data.aws_iam_policy_document.order_api.json
    order_processor = data.aws_iam_policy_document.order_processor.json
  }

  name   = "${local.lambda_functions[each.key].name}-inline"
  role   = aws_iam_role.lambda[each.key].id
  policy = each.value
}
