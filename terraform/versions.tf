terraform {
  # The exact binary version is pinned in mise.toml; this rejects incompatible versions.
  required_version = "~> 1.17.2"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0" # exact release is recorded in .terraform.lock.hcl
    }
  }
}
