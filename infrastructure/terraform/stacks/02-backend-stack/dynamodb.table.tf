# Tabela única do marketplace: PRODUCT#<id> e ORDER#<id> na mesma partition key.

resource "aws_dynamodb_table" "marketplace" {
  name         = "${local.name_prefix}-marketplace"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "pk"

  attribute {
    name = "pk"
    type = "S"
  }

  point_in_time_recovery {
    enabled = true
  }

  # Protege produtos e pedidos contra exclusão no serviço e no Terraform
  # (ADR-006, D7). A limpeza do laboratório segue o procedimento do ADR, §10.
  deletion_protection_enabled = true

  lifecycle {
    prevent_destroy = true
  }
}
