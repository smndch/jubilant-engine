locals {
  common_tags = {
    Environment = var.environment
    ManagedBy   = "terraform"
  }
}

# Resources go below. The stack intentionally starts with none.
