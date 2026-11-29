# Shared helpers for the scripts in this directory. Run the scripts from the repository
# root (the Makefile does) through `mise exec --` so the pinned tools are on PATH.

# BASH_SOURCE is reset inside a command substitution, so it is read here at the top level.
_here="${BASH_SOURCE[0]}"
[[ "$_here" == */* ]] || _here="./$_here"
REPO_ROOT="$(cd "${_here%/*}/.." && pwd)"
unset _here
cd "$REPO_ROOT"

# A kubeconfig inside the repository keeps your own ~/.kube/config untouched.
export KUBECONFIG="${KUBECONFIG:-$REPO_ROOT/.kube/config}"

log() {
  printf '\033[1;34m==> %s\033[0m\n' "$*"
}

die() {
  printf '\033[1;31mError: %s\033[0m\n' "$*" >&2
  exit 1
}

# terraform output -raw <name>, with a hint when the infrastructure does not exist yet.
tf_output() {
  terraform -chdir="$REPO_ROOT/terraform" output -raw "$1" 2>/dev/null \
    || die "Could not read the Terraform output '$1'. Run 'make apply' first."
}

# Default of a string Terraform variable, read from its declaration (works before the first apply).
tf_variable_default() {
  awk -v name="$1" '
    /^variable "/ { found = ($0 ~ "^variable \"" name "\"") }
    found && /^[[:space:]]*default[[:space:]]*=/ { print; exit }
  ' "$REPO_ROOT/terraform/variables.tf" | sed -E 's/.*default[[:space:]]*=[[:space:]]*"?([^"]*)"?.*/\1/'
}
