output "mysql_secret_arn" {
  value = aws_rds_cluster.db_cluster["aurora-mysql"].master_user_secret[0].secret_arn
}

output "postgres_secret_arn" {
  value = aws_rds_cluster.db_cluster["aurora-postgresql"].master_user_secret[0].secret_arn
}
