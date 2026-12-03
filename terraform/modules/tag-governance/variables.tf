variable "name_prefix" {
  description = "Prefix for resource names."
  type        = string
}

variable "required_tag_key" {
  description = "Tag key every EC2 instance must carry."
  type        = string
  default     = "CostCenter"
}

variable "create_config_recorder" {
  description = "Create the AWS Config recorder. Set false if the account already has one (only one per region is allowed)."
  type        = bool
  default     = true
}

variable "activate_cost_allocation_tag" {
  description = "Activate the required tag as a cost allocation tag. Only works once the tag appears in billing data (~24h after first use)."
  type        = bool
  default     = false
}
