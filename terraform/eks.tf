################################################################################
# EBS CSI driver permissions
################################################################################

# The EBS CSI driver creates and attaches the EBS volumes behind PersistentVolumeClaims.
# It authenticates with EKS Pod Identity: the role is attached to the driver's
# service account below, without an OIDC provider or a condition in the trust policy.
data "aws_iam_policy_document" "ebs_csi_trust" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole", "sts:TagSession"]

    principals {
      type        = "Service"
      identifiers = ["pods.eks.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "ebs_csi" {
  name               = "${local.name}-ebs-csi"
  assume_role_policy = data.aws_iam_policy_document.ebs_csi_trust.json
}

resource "aws_iam_role_policy_attachment" "ebs_csi" {
  role       = aws_iam_role.ebs_csi.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEBSCSIDriverPolicyV2"
}

################################################################################
# Cluster and node group
################################################################################

module "eks" {
  source  = "terraform-aws-modules/eks/aws"
  version = "~> 21.30"

  name               = local.name
  kubernetes_version = var.kubernetes_version

  # The module defaults to a private-only API endpoint. We reach the cluster from
  # a laptop, so the public endpoint is open, authenticated by IAM.
  endpoint_public_access       = true
  endpoint_public_access_cidrs = var.cluster_endpoint_public_access_cidrs

  # The identity running `terraform apply` becomes cluster-admin through an access entry.
  enable_cluster_creator_admin_permissions = true

  create_kms_key = var.create_kms_key

  vpc_id     = module.vpc.vpc_id
  subnet_ids = module.vpc.private_subnets

  # The module disables the add-ons EKS installs by default, so the cluster
  # networking stack is declared here. `before_compute` creates an add-on before
  # the first node joins, which the networking and the Pod Identity agent need.
  addons = {
    coredns    = {}
    kube-proxy = {}
    vpc-cni = {
      before_compute = true
    }
    eks-pod-identity-agent = {
      before_compute = true
    }
    aws-ebs-csi-driver = {
      before_compute = true
      pod_identity_association = [{
        role_arn        = aws_iam_role.ebs_csi.arn
        service_account = "ebs-csi-controller-sa"
      }]
    }
  }

  eks_managed_node_groups = {
    app = {
      ami_type       = "AL2023_x86_64_STANDARD"
      instance_types = [var.node_instance_type]
      capacity_type  = "ON_DEMAND"

      # One node and no autoscaler: the data volume can be attached to one node only.
      min_size     = 1
      max_size     = 1
      desired_size = 1

      subnet_ids = [local.node_subnet_id]
    }
  }
}
