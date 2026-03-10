provider "aws" {
  region = "us-east-1"

  default_tags {
    tags = {
      UserID      = "sofija"
      Environment = "dev"
      ManagedBy   = "terraform"
    }
  }
}