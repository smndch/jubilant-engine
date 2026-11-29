################################################################################
# Network
################################################################################

# Three kinds of subnets, one per Availability Zone:
#   - public:    internet-facing load balancers and the NAT gateway
#   - database:  RDS only, no route to the internet
#   - private:   EKS control plane and nodes, egress through the NAT gateway
module "vpc" {
  source  = "terraform-aws-modules/vpc/aws"
  version = "~> 6.9"

  name = local.name
  cidr = var.vpc_cidr

  azs              = local.azs
  private_subnets  = [for k in range(length(local.azs)) : cidrsubnet(var.vpc_cidr, 8, k)]
  database_subnets = [for k in range(length(local.azs)) : cidrsubnet(var.vpc_cidr, 8, k + 16)]
  public_subnets   = [for k in range(length(local.azs)) : cidrsubnet(var.vpc_cidr, 8, k + 48)]

  # The database subnets get their own route table, which stays without an internet route.
  create_database_subnet_group       = true
  create_database_subnet_route_table = true

  enable_dns_hostnames = true
  enable_nat_gateway   = true
  # One NAT gateway is enough for a single node and avoids a second Elastic IP.
  single_nat_gateway = true

  # These tags let the in-cluster load balancer controller find the right subnets.
  public_subnet_tags = {
    "kubernetes.io/role/elb" = 1
  }
  private_subnet_tags = {
    "kubernetes.io/role/internal-elb" = 1
  }
}
