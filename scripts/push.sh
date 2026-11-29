#!/usr/bin/env bash
# Push the image built by scripts/build.sh to the ECR repository created by Terraform.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

[ -f .image-tag ] || die "No .image-tag. Run scripts/build.sh first."
tag="$(cat .image-tag)"

region="$(tf_output aws_region)"
repository="$(tf_output ecr_repository_url)"
registry="${repository%%/*}" # host part of the repository URI

log "Logging in to ${registry}"
aws ecr get-login-password --region "$region" | docker login --username AWS --password-stdin "$registry"

log "Pushing ${repository}:${tag}"
docker tag "filedrop:${tag}" "${repository}:${tag}"
docker push "${repository}:${tag}"

log "Pushed. The login token is valid for 12 hours."
