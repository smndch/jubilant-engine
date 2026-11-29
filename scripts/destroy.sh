#!/usr/bin/env bash
# Remove the release and wait for the AWS resources it created (the load balancer and
# the data volume) to disappear, then let Terraform destroy the rest. Terraform asks
# for confirmation before destroying anything.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

release="${RELEASE:-filedrop}"
namespace="${NAMESPACE:-filedrop}"
region="$(tf_output aws_region)"
cluster="$(tf_output eks_cluster_name)"
vpc_id="$(tf_output vpc_id)"

log "Configuring kubectl for cluster ${cluster}"
aws eks update-kubeconfig --region "$region" --name "$cluster"

# Uninstalling the release deletes the Service, and with it the load balancer, and
# the PersistentVolumeClaim, and with it the EBS volume. A VPC cannot be deleted while
# either of them still has a network interface or a volume attachment in it.
log "Uninstalling the Helm release ${release}"
helm uninstall "$release" --namespace "$namespace" --wait --timeout 5m || true

log "Waiting for the data volume to be deleted"
for _ in $(seq 1 36); do
  [ -z "$(kubectl -n "$namespace" get persistentvolumeclaims -o name 2>/dev/null)" ] && break
  sleep 5
done
timeout 300 kubectl delete namespace "$namespace" --ignore-not-found \
  || echo "  The namespace is still being deleted. If 'terraform destroy' fails, wait and run it again."

# The load balancer is deleted by the cluster a few seconds after the Service is gone.
log "Waiting for the load balancer to be deleted"
for _ in $(seq 1 36); do
  left="$(aws elbv2 describe-load-balancers --region "$region" \
    --query "LoadBalancers[?starts_with(LoadBalancerName, 'k8s-${namespace:0:8}-${release:0:8}')].LoadBalancerName" \
    --output text)"
  [ -z "$left" ] && break
  sleep 5
done
[ -z "${left:-}" ] || echo "  Load balancer ${left} is still being deleted. If 'terraform destroy' fails on the VPC, wait a minute and run it again."

log "Destroying the infrastructure (Terraform asks for confirmation)"
terraform -chdir="$REPO_ROOT/terraform" destroy
rm -f .image-tag
