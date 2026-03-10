resource "aws_iam_policy" "bucket_policy" {
  name = "${var.bucket_name}-${var.environment}-s3-policy"

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = ["s3:ListBucket"]
        Resource = [var.bucket_arn]
      }
    ]
  })
}