output "budget_name" {
  description = "Name of the monthly cost budget."
  value       = aws_budgets_budget.monthly.name
}

output "alerts_topic_arn" {
  description = "SNS topic receiving budget alerts."
  value       = aws_sns_topic.alerts.arn
}

output "ec2_freeze_policy_arn" {
  description = "Policy the budget action attaches to the target role."
  value       = aws_iam_policy.ec2_freeze.arn
}
