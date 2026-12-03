output "operator_role_arn" {
  description = "Role to assume when demonstrating the tagging policy."
  value       = module.tag_governance.operator_role_arn
}

output "budget_name" {
  description = "Monthly cost budget name."
  value       = module.budget.budget_name
}

output "alerts_topic_arn" {
  description = "SNS topic for budget alerts."
  value       = module.budget.alerts_topic_arn
}

output "alb_url" {
  description = "URL of the Spot-backed workload."
  value       = module.spot_asg.alb_url
}

output "asg_name" {
  description = "Mixed-instances Auto Scaling Group name."
  value       = module.spot_asg.asg_name
}
