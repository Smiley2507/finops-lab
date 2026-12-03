variable "name_prefix" {
  description = "Prefix for resource names."
  type        = string
}

variable "instance_types" {
  description = "Interchangeable instance types; more types means more Spot pools to draw from."
  type        = list(string)
  default     = ["t3.micro", "t3a.micro", "t3.small", "t3a.small"]
}

variable "on_demand_base_capacity" {
  description = "Instances always launched On-Demand."
  type        = number
  default     = 1
}

variable "on_demand_percentage_above_base" {
  description = "Percentage of capacity above the base that is On-Demand; the rest is Spot."
  type        = number
  default     = 0
}

variable "min_size" {
  description = "Minimum instances in the group."
  type        = number
  default     = 1
}

variable "max_size" {
  description = "Maximum instances in the group."
  type        = number
  default     = 4
}

variable "desired_capacity" {
  description = "Initial desired instances; target tracking adjusts it afterwards."
  type        = number
  default     = 3
}

variable "target_cpu_percent" {
  description = "Average CPU utilization the scaling policy maintains."
  type        = number
  default     = 50
}

variable "instance_tags" {
  description = "Tags applied to launched instances and volumes (must include CostCenter)."
  type        = map(string)

  validation {
    condition     = contains(keys(var.instance_tags), "CostCenter")
    error_message = "instance_tags must include CostCenter to satisfy the tagging policy."
  }
}
