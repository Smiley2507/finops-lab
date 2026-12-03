output "state_bucket" {
  description = "S3 bucket to use in the root module's backend configuration."
  value       = aws_s3_bucket.state.bucket
}
