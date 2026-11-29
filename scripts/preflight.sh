#!/usr/bin/env bash
# Read-only checks to run before `terraform plan`. Nothing here creates or changes anything.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"

region="$(tf_variable_default aws_region)"
k8s_version="$(tf_variable_default kubernetes_version)"
node_type="$(tf_variable_default node_instance_type)"

failures=0
ok()   { printf '  \033[1;32mOK\033[0m    %s\n' "$*"; }
warn() { printf '  \033[1;33mWARN\033[0m  %s\n' "$*"; }
fail() { printf '  \033[1;31mFAIL\033[0m  %s\n' "$*"; failures=$((failures + 1)); }

log "Local tools"
for tool in terraform aws docker kubectl helm jq; do
  if command -v "$tool" >/dev/null 2>&1; then
    ok "$tool"
  else
    fail "$tool is not installed (run: mise install)"
  fi
done
if docker buildx version >/dev/null 2>&1; then
  ok "docker buildx $(docker buildx version | awk '{print $2}')"
else
  fail "docker buildx is missing: Docker 29 cannot build images without it"
fi
if docker info >/dev/null 2>&1; then
  ok "Docker daemon is reachable"
else
  fail "Docker daemon is not reachable"
fi

log "AWS identity (region ${region})"
if ! identity="$(aws sts get-caller-identity --output json 2>&1)"; then
  fail "aws sts get-caller-identity: $(grep -m1 . <<<"$identity")"
  exit 1
fi
account="$(jq -r .Account <<<"$identity")"
principal="$(jq -r .Arn <<<"$identity")"
ok "account ${account}"
ok "principal ${principal}"

log "Service quotas"
quota() {
  local value
  if ! value="$(aws service-quotas get-service-quota --region "$region" --service-code ec2 \
      --quota-code "$1" --query 'Quota.Value' --output text 2>/dev/null)"; then
    warn "$2: could not read the quota"
    return
  fi
  if [ "$value" = "Unlimited" ] || [ "$(jq -n "$value >= $3")" = "true" ]; then
    ok "$2: $value"
  else
    warn "$2: $value, the stack needs $3. Ask for an increase before 'terraform apply'."
  fi
}
quota L-1216C47A "Running On-Demand standard instances, vCPU" 2
quota L-0263D0A3 "EC2-VPC Elastic IPs" 1
quota L-FE5A380F "VPCs per region" 1

log "Kubernetes ${k8s_version} in ${region}"
version_info="$(aws eks describe-cluster-versions --region "$region" \
  --query "clusterVersions[?clusterVersion==\`${k8s_version}\`].[status,endOfStandardSupportDate]" \
  --output text 2>/dev/null || true)"
if [ -n "$version_info" ]; then
  ok "available until ${version_info}"
else
  warn "not listed by 'aws eks describe-cluster-versions'. See the support calendar:"
  warn "https://docs.aws.amazon.com/eks/latest/userguide/kubernetes-versions.html"
fi

log "Instance type ${node_type} in ${region}"
offerings="$(aws ec2 describe-instance-type-offerings --region "$region" --location-type availability-zone \
  --filters "Name=instance-type,Values=${node_type}" \
  --query 'InstanceTypeOfferings[].Location' --output text 2>/dev/null || true)"
if [ -n "$offerings" ]; then
  ok "offered in: $(tr '\t' ' ' <<<"$offerings")"
else
  fail "not offered in this region. Change node_instance_type in terraform/variables.tf."
fi

log "IAM permissions (simulated, nothing is changed)"
mapfile -t actions < <(grep -v '^#' docs/iam-actions.txt | grep -v '^[[:space:]]*$')
simulated=1
denied=""
# Batches keep each API call small.
for ((i = 0; i < ${#actions[@]}; i += 40)); do
  batch=("${actions[@]:i:40}")
  if ! result="$(aws iam simulate-principal-policy --policy-source-arn "$principal" \
      --action-names "${batch[@]}" \
      --query 'EvaluationResults[?EvalDecision!=`allowed`].[EvalActionName,EvalDecision]' \
      --output text 2>/dev/null)"; then
    simulated=0
    break
  fi
  denied="${denied}${result}"$'\n'
done
if [ "$simulated" = 1 ] && [ -z "${denied//[$'\n']/}" ]; then
  ok "all ${#actions[@]} actions in docs/iam-actions.txt are allowed"
elif [ "$simulated" = 1 ]; then
  warn "these actions would be denied. Terraform fails on the first one it needs:"
  printf '         %s\n' "$denied"
else
  warn "could not simulate the policy (the identity needs iam:SimulatePrincipalPolicy)."
  warn "compare your policy with the actions listed in docs/iam-actions.txt instead."
fi

echo
if [ "$failures" -eq 0 ]; then
  log "Preflight passed. Next: make plan"
else
  log "Preflight found ${failures} problem(s). Fix them before 'terraform plan'."
  exit 1
fi
