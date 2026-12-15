# Valores derivados e contrato da API como dados.
# Methods, integrations, permissions e CORS são gerados destes mapas.

locals {
  name_prefix = "residencia-f06"

  runtime_role_path    = "/residencia/runtime/"
  runtime_boundary_arn = "arn:aws:iam::${var.aws_account}:policy/ResidenciaBackendRuntimeBoundary"

  # Caminho relativo à stack até backend/lambdas. Os ZIPs são gerados por backend/package.sh.
  lambdas_dir = "${path.module}/../../../../backend/lambdas"

  # As três Lambdas da Sprint 2. A order-api usa x86_64 porque package.sh
  # publica o .NET com RID linux-x64; as funções Node usam arm64.
  lambda_functions = {
    catalog_api = {
      name         = "${local.name_prefix}-catalog-api"
      runtime      = "nodejs24.x"
      architecture = "arm64"
      handler      = "index.handler"
      package      = "${local.lambdas_dir}/01-catalog-backend-api-lambda/catalog-backend-api-lambda.zip"
      environment = {
        DATA_SOURCE              = "dynamodb"
        MARKETPLACE_TABLE_NAME   = aws_dynamodb_table.marketplace.name
        PRODUCT_IMAGES_BUCKET    = aws_s3_bucket.images.id
        UPLOAD_URL_TTL_SECONDS   = "900"
        DOWNLOAD_URL_TTL_SECONDS = "3600"
        ALLOWED_ORIGIN           = var.allowed_origin
      }
    }

    order_api = {
      name         = "${local.name_prefix}-order-api"
      runtime      = "dotnet8"
      architecture = "x86_64"
      handler      = "Residencia.Foundation.Orders::Residencia.Foundation.Orders.Function::FunctionHandler"
      package      = "${local.lambdas_dir}/02-order-backend-api-lambda/order-backend-api-lambda.zip"
      environment = {
        DATA_SOURCE            = "dynamodb"
        MARKETPLACE_TABLE_NAME = aws_dynamodb_table.marketplace.name
        ORDER_QUEUE_URL        = aws_sqs_queue.order_events.url
        ALLOWED_ORIGIN         = var.allowed_origin
      }
    }

    order_processor = {
      name         = "${local.name_prefix}-order-processor"
      runtime      = "nodejs24.x"
      architecture = "arm64"
      handler      = "index.handler"
      package      = "${local.lambdas_dir}/03-order-processor-lambda/order-processor-lambda.zip"
      environment = {
        DATA_SOURCE            = "dynamodb"
        MARKETPLACE_TABLE_NAME = aws_dynamodb_table.marketplace.name
      }
    }
  }

  # Recursos REST que recebem métodos.
  api_resource_ids = {
    products      = aws_api_gateway_resource.products.id
    product       = aws_api_gateway_resource.product.id
    orders        = aws_api_gateway_resource.orders.id
    seller_orders = aws_api_gateway_resource.seller_orders.id
  }

  # As sete operações de negócio. source_path alimenta o source_arn da lambda_permission.
  api_operations = {
    list_products      = { resource = "products", method = "GET", source_path = "products", function = "catalog_api" }
    create_product     = { resource = "products", method = "POST", source_path = "products", function = "catalog_api" }
    update_product     = { resource = "product", method = "PUT", source_path = "products/*", function = "catalog_api" }
    delete_product     = { resource = "product", method = "DELETE", source_path = "products/*", function = "catalog_api" }
    create_order       = { resource = "orders", method = "POST", source_path = "orders", function = "order_api" }
    list_buyer_orders  = { resource = "orders", method = "GET", source_path = "orders", function = "order_api" }
    list_seller_orders = { resource = "seller_orders", method = "GET", source_path = "seller/orders", function = "order_api" }
  }

  # Preflight: apenas os métodos de cada recurso, mais OPTIONS.
  cors_allowed_methods = {
    products      = "GET,POST,OPTIONS"
    product       = "PUT,DELETE,OPTIONS"
    orders        = "GET,POST,OPTIONS"
    seller_orders = "GET,OPTIONS"
  }

  cors_allowed_headers = "Content-Type,Authorization"
}
