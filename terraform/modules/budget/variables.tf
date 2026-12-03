variable "name_prefix" {
  description = "Prefix for resource names."
  type        = string
}

variable "monthly_limit_usd" {
  description = "Monthly cost budget in USD."
  type        = number
  default     = 50
}

variable "alert_emails" {
  description = "Email addresses subscribed to budget alerts. Each must confirm the SNS subscription."
  type        = list(string)

  validation {
    condition     = length(var.alert_emails) > 0
    error_message = "Provide at least one alert email."
  }
}

variable "forecast_threshold_percent" {
  description = "Alert when forecasted spend exceeds this percentage of the budget."
  type        = number
  default     = 100
}

variable "actual_threshold_percent" {
  description = "Alert when actual spend exceeds this percentage of the budget."
  type        = number
  default     = 80
}

variable "action_threshold_percent" {
  description = "Actual spend percentage at which the EC2 freeze policy is attached."
  type        = number
  default     = 100
}

variable "target_role_name" {
  description = "IAM role the budget action restricts when the action threshold is crossed."
  type        = string
}
