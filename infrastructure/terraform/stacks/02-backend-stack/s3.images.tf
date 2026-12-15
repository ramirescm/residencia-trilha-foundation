# Bucket privado das imagens de produto. Upload e leitura usam URLs pré-assinadas
# geradas pela Lambda de catálogo; o CORS libera GET/PUT apenas para o frontend.

resource "aws_s3_bucket" "images" {
  bucket = var.images_bucket_name

  # A role de provisionamento não pode apagar objetos (ADR-006, D8). Antes de um
  # destroy, o bucket precisa ser esvaziado por uma identidade autorizada pelo
  # administrador; com false, o destroy falha de forma explícita se houver objetos.
  force_destroy = false
}

resource "aws_s3_bucket_public_access_block" "images" {
  bucket = aws_s3_bucket.images.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_ownership_controls" "images" {
  bucket = aws_s3_bucket.images.id

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "images" {
  bucket = aws_s3_bucket.images.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_cors_configuration" "images" {
  bucket = aws_s3_bucket.images.id

  cors_rule {
    allowed_methods = ["GET", "PUT"]
    allowed_origins = [var.allowed_origin]
    allowed_headers = ["*"]
    max_age_seconds = 3600
  }
}
