# The bucket name is account-specific: pass it with -backend-config="bucket=<state_bucket output from bootstrap>".
terraform {
  backend "s3" {
    key          = "finops-lab/terraform.tfstate"
    region       = "eu-west-1"
    encrypt      = true
    use_lockfile = true
  }
}
