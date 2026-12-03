module "tag_governance" {
  source = "./modules/tag-governance"

  name_prefix                  = var.name_prefix
  create_config_recorder       = var.create_config_recorder
  activate_cost_allocation_tag = var.activate_cost_allocation_tag
}

module "budget" {
  source = "./modules/budget"

  name_prefix       = var.name_prefix
  monthly_limit_usd = var.monthly_budget_usd
  alert_emails      = var.alert_emails
  target_role_name  = module.tag_governance.operator_role_name
}

module "spot_asg" {
  source = "./modules/spot-asg"

  name_prefix   = var.name_prefix
  instance_tags = var.tags
}
