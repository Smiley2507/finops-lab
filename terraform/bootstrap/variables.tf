variable "region" {
  description = "AWS region for the state bucket."
  type        = string
  default     = "eu-west-1"
}

variable "project" {
  description = "Name prefix for bootstrap resources."
  type        = string
  default     = "finops-lab"
}

variable "github_repository" {
  description = "GitHub repository allowed to assume the CI role, as owner/name."
  type        = string
}

variable "tags" {
  description = "Tags applied to every resource."
  type        = map(string)
  default = {
    Project     = "finops-lab"
    CostCenter  = "platform"
    Environment = "sandbox"
    ManagedBy   = "terraform"
  }
}
