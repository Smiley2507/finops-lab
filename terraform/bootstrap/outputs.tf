output "state_bucket" {
  description = "S3 bucket to use in the root module's backend configuration."
  value       = aws_s3_bucket.state.bucket
}

output "github_actions_role_arn" {
  description = "Role ARN to store as the AWS_ROLE_ARN repository variable."
  value       = aws_iam_role.github_actions.arn
}
