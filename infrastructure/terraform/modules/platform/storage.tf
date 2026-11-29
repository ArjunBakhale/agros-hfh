resource "aws_kms_key" "data" {
  description         = "${local.name} application data"
  enable_key_rotation = true
}
resource "aws_db_subnet_group" "db" {
  name       = local.name
  subnet_ids = values(aws_subnet.db)[*].id
}
resource "aws_db_instance" "db" {
  identifier                    = local.name
  engine                        = "postgres"
  engine_version                = "16"
  instance_class                = var.multi_az ? "db.t4g.small" : "db.t4g.micro"
  allocated_storage             = 20
  storage_type                  = "gp3"
  db_name                       = "agros"
  username                      = "bootstrap_admin"
  manage_master_user_password   = true
  master_user_secret_kms_key_id = aws_kms_key.data.arn
  publicly_accessible           = false
  storage_encrypted             = true
  kms_key_id                    = aws_kms_key.data.arn
  multi_az                      = var.multi_az
  deletion_protection           = var.deletion_protection
  backup_retention_period       = var.backup_days
  skip_final_snapshot           = false
  final_snapshot_identifier     = "${local.name}-final"
  db_subnet_group_name          = aws_db_subnet_group.db.name
  vpc_security_group_ids        = [aws_security_group.sg["db"].id]
}
resource "aws_s3_bucket" "app" { bucket_prefix = "${local.name}-" }
resource "aws_s3_bucket_server_side_encryption_configuration" "app" {
  bucket = aws_s3_bucket.app.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = aws_kms_key.data.arn
    }
  }
}
resource "aws_s3_bucket_public_access_block" "app" {
  bucket                  = aws_s3_bucket.app.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}
resource "aws_sqs_queue" "dlq" {
  name                      = "${local.name}-dlq"
  kms_master_key_id         = aws_kms_key.data.arn
  message_retention_seconds = 1209600
}
resource "aws_sqs_queue" "calls" {
  name                       = "${local.name}-calls"
  kms_master_key_id          = aws_kms_key.data.arn
  visibility_timeout_seconds = 120
  redrive_policy             = jsonencode({ deadLetterTargetArn = aws_sqs_queue.dlq.arn, maxReceiveCount = 5 })
}
resource "aws_secretsmanager_secret" "app" {
  for_each   = toset(["api-token", "web-token", "api-db", "worker-db", "migration-db"])
  name       = "${local.name}/${each.key}"
  kms_key_id = aws_kms_key.data.arn
}
