module "s3_bucket" {
  source = "../../modules/s3-bucket"

  bucket_name       = "sofija-app"
  environment       = "prod"
  enable_versioning = true
}