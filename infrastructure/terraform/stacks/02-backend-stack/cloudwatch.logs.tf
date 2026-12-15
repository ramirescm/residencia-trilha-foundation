# Log groups criados antes das funções, com retenção definida.
# Como o Terraform cria o grupo, as roles não precisam de logs:CreateLogGroup.

resource "aws_cloudwatch_log_group" "lambda" {
  for_each = local.lambda_functions

  name              = "/aws/lambda/${each.value.name}"
  retention_in_days = var.log_retention_days
}
