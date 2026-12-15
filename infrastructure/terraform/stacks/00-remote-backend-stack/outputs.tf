# Implemente os outputs state_s3_bucket_id e state_s3_bucket_region do roteiro.
# A frontend stack usará esses valores no backend.tf, depois do apply desta stack.
output "state_s3_bucket_id" {
  value = aws_s3_bucket.state.id
}

output "state_s3_bucket_region" {
  value = var.aws_region
}
