# No output is sensitive: the database password lives in Secrets Manager and is read
# by scripts/deploy.sh at deploy time, never by Terraform.

output "aws_region" {
  description = "Region the stack deploys into."
  value       = var.aws_region
}

output "ecr_repository_url" {
  description = "URI of the ECR repository, to tag and push the image to."
  value       = aws_ecr_repository.app.repository_url
}

output "eks_cluster_name" {
  description = "Name of the EKS cluster."
  value       = module.eks.cluster_name
}

output "eks_cluster_endpoint" {
  description = "URL of the Kubernetes API server."
  value       = module.eks.cluster_endpoint
}

output "vpc_id" {
  description = "ID of the VPC."
  value       = module.vpc.vpc_id
}

output "db_host" {
  description = "Hostname of the RDS instance."
  value       = aws_db_instance.db.address
}

output "db_port" {
  description = "Port of the RDS instance."
  value       = aws_db_instance.db.port
}

output "db_name" {
  description = "Name of the application database."
  value       = aws_db_instance.db.db_name
}

output "db_master_user_secret_arn" {
  description = "ARN of the Secrets Manager secret that holds the database credentials ({\"username\", \"password\"})."
  value       = aws_db_instance.db.master_user_secret[0].secret_arn
}

output "configure_kubectl" {
  description = "Command that writes a kubeconfig entry for the cluster."
  value       = "aws eks update-kubeconfig --region ${var.aws_region} --name ${module.eks.cluster_name}"
}
