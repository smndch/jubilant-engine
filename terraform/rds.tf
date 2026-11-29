################################################################################
# Database
################################################################################

resource "aws_security_group" "db" {
  name        = "${local.name}-db"
  description = "PostgreSQL for File Drop, reachable from the EKS nodes only"
  vpc_id      = module.vpc.vpc_id

  # No egress rule on purpose: the database only answers connections.
}

resource "aws_vpc_security_group_ingress_rule" "db_from_nodes" {
  security_group_id            = aws_security_group.db.id
  description                  = "PostgreSQL from the EKS nodes"
  from_port                    = 5432
  to_port                      = 5432
  ip_protocol                  = "tcp"
  referenced_security_group_id = module.eks.node_security_group_id
}

resource "aws_db_instance" "db" {
  identifier     = local.name
  engine         = "postgres"
  instance_class = var.db_instance_class

  allocated_storage = var.db_allocated_storage
  storage_type      = "gp3"
  storage_encrypted = true

  db_name  = var.db_name
  username = var.db_username

  # RDS generates the master password and stores it in Secrets Manager.
  # Terraform only ever sees the secret ARN, never the password.
  manage_master_user_password = true

  vpc_security_group_ids = [aws_security_group.db.id]
  db_subnet_group_name   = module.vpc.database_subnet_group_name
  publicly_accessible    = false

  # A sandbox database: nothing is kept when it is destroyed.
  skip_final_snapshot      = true
  delete_automated_backups = true
  deletion_protection      = false
  apply_immediately        = true
}

# RDS turns on automatic rotation for that secret, every 7 days by default. The chart
# injects the password as an environment variable, which the application reads once when
# it starts: a rotated password would cut it off from its database until the pod restarts.
# Rotation is turned off here. See "Database credentials" in the README.
resource "aws_secretsmanager_secret_rotation" "db" {
  secret_id        = aws_db_instance.db.master_user_secret[0].secret_arn
  rotation_enabled = false
}
