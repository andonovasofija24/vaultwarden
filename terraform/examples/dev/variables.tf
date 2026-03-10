variable "buckets" {
  description = "Map of S3 buckets"
  type = map(object({
    environment       = string
    enable_versioning = bool
  }))
}

variable "environment" {
  description = "Environment name (dev, prod, etc.)"
  type        = string
}