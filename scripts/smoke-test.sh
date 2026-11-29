#!/usr/bin/env bash
# Exercise the deployed service through its load balancer, including a pod restart:
# the same file must be downloadable afterwards, which proves that the metadata (RDS)
# and the content (EBS volume) both survive the restart.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

release="${RELEASE:-filedrop}"
namespace="${NAMESPACE:-filedrop}"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

base_url="http://$(kubectl -n "$namespace" get service "$release" -o jsonpath='{.status.loadBalancer.ingress[0].hostname}')"
[ "$base_url" != "http://" ] || die "The Service has no external address yet."

log "Health, against ${base_url}"
echo "  /healthz: $(curl -fsS --max-time 10 "$base_url/healthz")"
echo "  /readyz:  $(curl -fsS --max-time 10 "$base_url/readyz")"

log "Upload a file, then download it through the load balancer"
head -c 1M /dev/urandom > "$work/uploaded.bin"
id="$(curl -fsS --max-time 60 -F "file=@$work/uploaded.bin" "$base_url/files" | jq -r .id)"
echo "  uploaded 1 MiB, id ${id}"
curl -fsS --max-time 60 -o "$work/downloaded.bin" "$base_url/files/$id"
[ "$(sha256sum < "$work/uploaded.bin")" = "$(sha256sum < "$work/downloaded.bin")" ] \
  || die "The downloaded file differs from the uploaded one."

log "Restart the pod, then download the same file again"
kubectl -n "$namespace" rollout restart "deployment/${release}"
kubectl -n "$namespace" rollout status "deployment/${release}" --timeout=300s
# The load balancer health-checks the new pod before sending traffic to it.
restarted=""
for _ in $(seq 1 24); do
  if curl -fsS --max-time 60 -o "$work/after-restart.bin" "$base_url/files/$id"; then restarted=1; break; fi
  sleep 5
done
[ -n "$restarted" ] || die "The file could not be downloaded after the restart."
[ "$(sha256sum < "$work/uploaded.bin")" = "$(sha256sum < "$work/after-restart.bin")" ] \
  || die "The file changed after the restart."

echo
log "Smoke test passed: metadata and file content survived a pod restart."
