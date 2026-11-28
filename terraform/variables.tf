variable "aws_region" {
  description = "AWS region the stack deploys into."
  type        = string
  default     = "eu-west-1"
}

variable "environment" {
  description = "Environment name, applied as a tag to every taggable resource (dev, staging, prod)."
  type        = string
  default     = "dev"
}
