locals {
  common_tags = {
    Environment = var.environment
    ManagedBy   = "terraform"
  }

  # One name for every resource: cluster, node group, repository, database.
  name = "filedrop-${var.environment}"

  # The zones the region offers, up to the number asked for.
  azs = slice(
    data.aws_availability_zones.available.names,
    0,
    min(var.az_count, length(data.aws_availability_zones.available.names)),
  )

  # The node group runs in a single Availability Zone, the same as the NAT gateway.
  # Uploaded files live on one EBS volume, which exists in one zone only: a node
  # replaced in another zone could never reattach it.
  node_subnet_id = module.vpc.private_subnets[0]
}

data "aws_availability_zones" "available" {
  filter {
    name   = "opt-in-status"
    values = ["opt-in-not-required"]
  }

  state = "available"
}
