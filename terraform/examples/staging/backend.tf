terraform {
  backend "s3" {
    bucket       = "sofija-tf-state-1771857039"
    key          = "environments/staging/terraform.tfstate"
    region       = "us-east-1"
    encrypt      = true
    use_lockfile = true
  }
}