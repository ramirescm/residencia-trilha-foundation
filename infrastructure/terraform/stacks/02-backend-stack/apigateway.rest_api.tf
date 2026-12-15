# REST API e árvore de recursos:
# /products, /products/{id}, /orders, /seller e /seller/orders.

resource "aws_api_gateway_rest_api" "marketplace" {
  name        = "${local.name_prefix}-rest-api"
  description = "Marketplace da Trilha Foundation (Sprint 2 recriada em Terraform)."
}

resource "aws_api_gateway_resource" "products" {
  rest_api_id = aws_api_gateway_rest_api.marketplace.id
  parent_id   = aws_api_gateway_rest_api.marketplace.root_resource_id
  path_part   = "products"
}

resource "aws_api_gateway_resource" "product" {
  rest_api_id = aws_api_gateway_rest_api.marketplace.id
  parent_id   = aws_api_gateway_resource.products.id
  path_part   = "{id}"
}

resource "aws_api_gateway_resource" "orders" {
  rest_api_id = aws_api_gateway_rest_api.marketplace.id
  parent_id   = aws_api_gateway_rest_api.marketplace.root_resource_id
  path_part   = "orders"
}

resource "aws_api_gateway_resource" "seller" {
  rest_api_id = aws_api_gateway_rest_api.marketplace.id
  parent_id   = aws_api_gateway_rest_api.marketplace.root_resource_id
  path_part   = "seller"
}

resource "aws_api_gateway_resource" "seller_orders" {
  rest_api_id = aws_api_gateway_rest_api.marketplace.id
  parent_id   = aws_api_gateway_resource.seller.id
  path_part   = "orders"
}
