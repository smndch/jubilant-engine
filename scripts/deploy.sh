#!/usr/bin/env bash
# Deploy the Helm chart: kubeconfig, database Secret, release, then wait for the
# load balancer. The database password goes from Secrets Manager to the Kubernetes
# Secret through stdin: it is never an argument, never printed, never on disk in the repo.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

release="${RELEASE:-filedrop}"
namespace="${NAMESPACE:-filedrop}"

[ -f .image-tag ] || die "No .image-tag. Run scripts/build.sh and scripts/push.sh first."
image_tag="$(cat .image-tag)"

region="$(tf_output aws_region)"
cluster="$(tf_output eks_cluster_name)"
repository="$(tf_output ecr_repository_url)"
secret_arn="$(tf_output db_master_user_secret_arn)"

log "Configuring kubectl for cluster ${cluster} (kubeconfig: ${KUBECONFIG})"
mkdir -p "$(dirname "$KUBECONFIG")"
aws eks update-kubeconfig --region "$region" --name "$cluster"

log "Waiting for the nodes to be Ready"
kubectl wait --for=condition=Ready nodes --all --timeout=600s

log "Creating namespace ${namespace}, enforcing the restricted Pod Security Standard"
kubectl get namespace "$namespace" >/dev/null 2>&1 || kubectl create namespace "$namespace"
kubectl label namespace "$namespace" --overwrite \
  pod-security.kubernetes.io/enforce=restricted \
  pod-security.kubernetes.io/enforce-version=latest

log "Checking that the database password does not rotate"
# RDS turns on automatic rotation for that secret. The application reads the password once,
# at start, so a rotation would cut it off from its database. Terraform turns rotation off;
# this check makes sure of it, instead of failing silently days later.
rotation="$(aws secretsmanager describe-secret --region "$region" --secret-id "$secret_arn" \
  --query 'RotationEnabled' --output text)"
[ "$rotation" = "False" ] || die "Rotation is still enabled on the database secret. The application would lose access at the next rotation. Run 'terraform -chdir=terraform apply' (it turns rotation off), then 'make deploy' again. Secret: ${secret_arn}"

log "Reading the database credentials from Secrets Manager"
credentials="$(aws secretsmanager get-secret-value --region "$region" --secret-id "$secret_arn" \
  --query SecretString --output text)"
# psycopg 3 reads a URI: any reserved character in the user name or the password must be
# percent-encoded, which jq's @uri does.
database_url="$(
  jq --arg host "$(tf_output db_host)" --arg port "$(tf_output db_port)" --arg name "$(tf_output db_name)" \
    '. + {host: $host, port: $port, name: $name}' <<<"$credentials" \
  | jq -r '"postgresql://\(.username|@uri):\(.password|@uri)@\(.host):\(.port)/\(.name)"'
)"
unset credentials

log "Creating the database Secret ${release}-db"
secret_file="$(mktemp)"
trap 'rm -f "$secret_file"' EXIT
umask 077
printf 'DATABASE_URL=%s\n' "$database_url" > "$secret_file"
unset database_url
kubectl -n "$namespace" create secret generic "${release}-db" --from-env-file="$secret_file" \
  --dry-run=client -o yaml | kubectl apply -f -
rm -f "$secret_file"

log "Installing the Helm release ${release} (image ${image_tag})"
helm upgrade --install "$release" chart/ \
  --namespace "$namespace" \
  --set image.repository="$repository" \
  --set image.tag="$image_tag" \
  --set database.existingSecret="${release}-db" \
  --wait --timeout 10m

log "Waiting for the load balancer address"
hostname=""
for _ in $(seq 1 60); do
  hostname="$(kubectl -n "$namespace" get service "$release" -o jsonpath='{.status.loadBalancer.ingress[0].hostname}')"
  [ -n "$hostname" ] && break
  sleep 5
done
[ -n "$hostname" ] || die "The Service got no external address. Check: kubectl -n ${namespace} describe svc ${release}"

log "Waiting for http://${hostname}/readyz"
ready=""
for _ in $(seq 1 36); do
  if curl -fsS -o /dev/null --max-time 5 "http://${hostname}/readyz"; then ready=1; break; fi
  sleep 5
done
[ -n "$ready" ] || die "The service does not answer /readyz. Check: kubectl -n ${namespace} get pods"

log "File Drop is up: http://${hostname}"
