output "operator_role_name" {
  description = "Name of the workload operator role."
  value       = aws_iam_role.operator.name
}

output "operator_role_arn" {
  description = "ARN of the workload operator role."
  value       = aws_iam_role.operator.arn
}

output "config_rule_name" {
  description = "Name of the required-tags Config rule."
  value       = aws_config_config_rule.required_tags.name
}
