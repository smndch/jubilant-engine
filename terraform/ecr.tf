################################################################################
# Container registry
################################################################################

resource "aws_ecr_repository" "app" {
  name = var.ecr_repository_name

  # Tags are immutable, so a deployment always refers to the exact image that was
  # built: every build gets a unique tag (the git commit).
  image_tag_mutability = "IMMUTABLE"

  image_scanning_configuration {
    scan_on_push = true
  }

  encryption_configuration {
    encryption_type = "AES256"
  }

  # Lets `terraform destroy` delete the repository even when it still holds images.
  force_delete = true
}

resource "aws_ecr_lifecycle_policy" "app" {
  repository = aws_ecr_repository.app.name

  policy = jsonencode({
    rules = [
      {
        rulePriority = 1
        description  = "Keep only the last ${var.ecr_keep_last_n_images} images"
        selection = {
          tagStatus   = "any"
          countType   = "imageCountMoreThan"
          countNumber = var.ecr_keep_last_n_images
        }
        action = {
          type = "expire"
        }
      }
    ]
  })
}
