#!/usr/bin/env bash
# Build the application image and record its tag in .image-tag.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

tag="$(git rev-parse --short HEAD)"
# ECR tags are immutable, so an uncommitted tree gets a unique suffix: the push can
# never be rejected, and the tag still tells which commit the image was built from.
if [ -n "$(git status --porcelain --untracked-files=no)" ]; then
  tag="${tag}-dirty-$(date +%s)"
fi

log "Building app/ as filedrop:${tag}"
# The node group runs on x86_64: the image must be linux/amd64 whatever the build machine is.
docker build --platform linux/amd64 -t "filedrop:${tag}" app/

printf '%s\n' "$tag" > .image-tag
log "Tag ${tag} recorded in .image-tag"
