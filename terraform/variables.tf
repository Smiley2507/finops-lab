variable "region" {
  description = "AWS region to deploy into."
  type        = string
  default     = "eu-west-1"
}

variable "name_prefix" {
  description = "Prefix for resource names."
  type        = string
  default     = "finops-lab"
}

variable "tags" {
  description = "Tags applied to every resource; CostCenter is mandatory under the tagging policy."
  type        = map(string)
  default = {
    Project     = "finops-lab"
    CostCenter  = "platform"
    Environment = "sandbox"
    Owner       = "cloud-team"
    ManagedBy   = "terraform"
  }

  validation {
    condition     = contains(keys(var.tags), "CostCenter")
    error_message = "tags must include CostCenter."
  }
}

variable "monthly_budget_usd" {
  description = "Monthly cost budget in USD."
  type        = number
  default     = 50
}

variable "alert_emails" {
  description = "Email addresses that receive budget alerts."
  type        = list(string)
}

variable "create_config_recorder" {
  description = "Create the AWS Config recorder; set false if the account already has one."
  type        = bool
  default     = true
}

variable "activate_cost_allocation_tag" {
  description = "Activate CostCenter as a cost allocation tag (enable after the tag shows up in billing, ~24h)."
  type        = bool
  default     = false
}
