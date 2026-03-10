# S3

module "s3_bucket" {
  for_each = var.buckets

  source = "../../modules/s3-bucket"

  bucket_name       = each.key
  environment       = each.value.environment
  enable_versioning = each.value.enable_versioning
}

module "s3_policy" {
  for_each = var.buckets

  source      = "../../modules/s3-policy"
  bucket_arn  = module.s3_bucket[each.key].bucket_arn
  bucket_name = each.key
  environment = var.environment
}

# VPC

module "vpc" {
  source  = "terraform-aws-modules/vpc/aws"
  version = "5.1.2"

  name = "sofija-dev-vpc"
  cidr = "10.4.0.0/16"

  azs             = ["us-east-1a", "us-east-1b", "us-east-1c"]
  public_subnets  = ["10.4.1.0/24", "10.4.2.0/24"]
  private_subnets = ["10.4.101.0/24", "10.4.102.0/24"]

  enable_nat_gateway = true
  single_nat_gateway = true
}

# #ECR

module "ecr" {
  source = "terraform-aws-modules/ecr/aws"

  repository_name = "sofija-vaultwarden"

  create_lifecycle_policy = true

  repository_lifecycle_policy = jsonencode({
    rules = [
      {
        rulePriority = 1,
        description  = "Keep last 30 images",
        selection = {
          tagStatus     = "tagged",
          tagPrefixList = ["v"],
          countType     = "imageCountMoreThan",
          countNumber   = 30
        },
        action = {
          type = "expire"
        }
      }
    ]
  })

  tags = {
    Terraform   = "true"
    Environment = "dev"
  }
}

# DATABASE

resource "aws_rds_cluster" "db_cluster" {
  for_each                = toset(["aurora-mysql", "aurora-postgresql"]) 
  cluster_identifier      = "${each.key}-cluster"
  engine                  = each.key
  
  master_username         = "dbadmin" 
  
  manage_master_user_password = true
  master_user_secret_kms_key_id = aws_kms_key.db_secrets.key_id

  db_subnet_group_name   = aws_db_subnet_group.db_net.name
  vpc_security_group_ids = [aws_security_group.db_sg.id]
  skip_final_snapshot    = true
}

resource "aws_db_instance" "mariadb" {
  identifier                  = "mariadb-standalone"
  engine                      = "mariadb"
  instance_class              = "db.t3.micro"
  allocated_storage           = 20
  
  username                    = "dbadmin" 

  manage_master_user_password = true
  master_user_secret_kms_key_id = aws_kms_key.db_secrets.key_id

  db_subnet_group_name   = aws_db_subnet_group.db_net.name
  vpc_security_group_ids = [aws_security_group.db_sg.id]
  skip_final_snapshot    = true
}

resource "aws_rds_cluster_instance" "cluster_instances" {
  for_each           = aws_rds_cluster.db_cluster
  identifier         = "${each.value.cluster_identifier}-instance"
  cluster_identifier = each.value.id
  
  instance_class     = "db.t3.medium" 
  engine             = each.value.engine
  db_subnet_group_name = aws_db_subnet_group.db_net.name
}


resource "aws_db_subnet_group" "db_net" {
  name       = "sofija-database-subnets"
  subnet_ids = module.vpc.private_subnets
}


resource "aws_security_group" "db_sg" {
  name        = "sofija-database-security-group"
  vpc_id      = module.vpc.vpc_id
  tags        = { Name = "db-security-group" }
}

resource "aws_vpc_security_group_ingress_rule" "db_ingress" {
  for_each                     = { mysql = 3306, pg = 5432 }
  security_group_id            = aws_security_group.db_sg.id
  from_port                    = each.value
  to_port                      = each.value
  ip_protocol                  = "tcp"
  referenced_security_group_id = aws_security_group.app_sg.id 
}

resource "aws_kms_key" "db_secrets" {
  description             = "KMS key for RDS master user secrets"
  deletion_window_in_days = 7
  enable_key_rotation     = true
}

resource "aws_kms_alias" "db_secrets_alias" {
  name          = "alias/db-secrets"
  target_key_id = aws_kms_key.db_secrets.key_id
}

resource "aws_security_group" "app_sg" {
  name        = "app-server-sg"
  description = "Security group for the application accessing the DB"
  vpc_id      = module.vpc.vpc_id 
}

#ACM

module "certificate" {
  source = "../../modules/acm-certificate"

  domain_name     = "sofijatf.interns.lokadevops.com"
  route53_zone_id = "Z06961462OB1EZF2YJGAP" 
}

resource "aws_route53_record" "www" {
  zone_id = "Z06961462OB1EZF2YJGAP"
  name    = "sofijatf.interns.lokadevops.com"
  type    = "A"

  alias {
    name                   = module.alb.dns_name
    zone_id                = module.alb.zone_id
    evaluate_target_health = true
  }
}

#ALB

resource "aws_security_group" "alb" {
  name   = "sofija-dev-alb-sg"
  vpc_id = module.vpc.vpc_id

  ingress {
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

module "alb" {
  source  = "terraform-aws-modules/alb/aws"
  version = "10.5.0"

  name               = "sofija-vaultwarden-alb"
  load_balancer_type = "application"
  vpc_id             = module.vpc.vpc_id
  subnets            = module.vpc.public_subnets

  target_groups = {
    vaultwarden = {
      name              = "sofija-vw-tg"
      protocol          = "HTTP"
      port              = 80
      target_type       = "ip"
      create_attachment = false 
      health_check = {
        path    = "/health"
        matcher = "200"
      }
    }
    ws = {
      name              = "sofija-vw-ws-tg"
      protocol          = "HTTP"
      port              = 3012
      target_type       = "ip"
      create_attachment = false
    }
  }

  listeners = {
    http = {
      port     = 80
      protocol = "HTTP"
      redirect = {
        port        = "443"
        protocol    = "HTTPS"
        status_code = "HTTP_301"
      }
    }

    https = {
      port            = 443
      protocol        = "HTTPS"
      certificate_arn = module.certificate.certificate_arn

      forward = {
        target_group_key = "vaultwarden"
      }

      rules = {
        notifications = {
          priority = 10
          actions = [{
            type = "forward"
            forward = {
              target_group_key = "ws"
            }
          }]
          conditions = [{
            path_pattern = {
              values = ["/notifications/hub"]
            }
          }]
        }
      }
    }
  }
}

# #ECS, TASK DEFINTION

# module "ecs" {
#   source  = "terraform-aws-modules/ecs/aws"
#   version = "5.11.4"

#   cluster_name = "sofija-vaultwarden-cluster"

#   services = {
#     vaultwarden = {
#       cpu    = 512
#       memory = 1024
      
#       container_definitions = {
#         vaultwarden = {
#           image = "${module.ecr.repository_url}:latest"
#           essential = true
#           port_mappings = [
#             { containerPort = 80, hostPort = 80, protocol = "tcp" },
#             { containerPort = 3012, hostPort = 3012, protocol = "tcp" } 
#           ]
#           environment = [
#             { name = "DATABASE_URL", value = "postgresql://dbadmin@${aws_rds_cluster.db_cluster["aurora-postgresql"].endpoint}:5432/vaultwarden" },
#             { name = "DOMAIN", value = "https://vw.domain.tld" }
#           ]
#           mount_points = [
#             { sourceVolume = "vaultwarden-data", containerPath = "/data", readOnly = false }
#           ]
#         }
#       }

#       load_balancer = {
#         main = {
#           target_group_arn = module.alb.target_groups["vaultwarden"].arn
#           container_name   = "vaultwarden"
#           container_port   = 80
#         }
#         websockets = {
#           target_group_arn = module.alb.target_groups["ws"].arn
#           container_name   = "vaultwarden"
#           container_port   = 3012
#         }
#       }
#       subnet_ids = module.vpc.private_subnets
#       volumes = {
#         vaultwarden-data = {
#           efs_volume_configuration = {
#             file_system_id          = module.efs.id
#             transit_encryption      = "ENABLED"
#             root_directory          = "/"
#           }
#         }
#       }
#     }
#   }
# }

