# As três Lambdas da Sprint 2. O Terraform publica o pacote inicial gerado por
# backend/package.sh; releases posteriores são da pipeline (update-function-code),
# por isso filename e source_code_hash ficam fora do controle de drift.

resource "aws_lambda_function" "backend" {
  for_each = local.lambda_functions

  function_name = each.value.name
  role          = aws_iam_role.lambda[each.key].arn
  runtime       = each.value.runtime
  handler       = each.value.handler
  architectures = [each.value.architecture]
  memory_size   = 256
  timeout       = 15

  filename         = each.value.package
  source_code_hash = filebase64sha256(each.value.package)

  environment {
    variables = each.value.environment
  }

  tracing_config {
    mode = "Active"
  }

  depends_on = [
    aws_cloudwatch_log_group.lambda,
    aws_iam_role_policy.lambda,
  ]

  lifecycle {
    ignore_changes = [filename, source_code_hash]
  }
}
