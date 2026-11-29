SHELL := /bin/bash
.DEFAULT_GOAL := help

# Tools pinned in mise.toml. mise is optional: when it is on PATH, every recipe runs with the
# pinned versions; without it, terraform, kubectl and helm are taken from PATH.
MISE := $(shell command -v mise >/dev/null 2>&1 && echo 'mise exec --')
# kubeconfig written inside the repository, so ~/.kube/config is left untouched.
export KUBECONFIG = $(CURDIR)/.kube/config
RELEASE ?= filedrop
NAMESPACE ?= filedrop
export RELEASE NAMESPACE

.PHONY: help
help: ## List the targets
	@grep -hE '^[a-zA-Z_-]+:.*?## ' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*?## "}; {printf "  \033[36m%-14s\033[0m %s\n", $$1, $$2}'

.PHONY: mise-install
mise-install: ## (Optional) Install Terraform, kubectl and Helm at the versions pinned in mise.toml
	@command -v mise >/dev/null 2>&1 || { echo "mise is not installed. Install it (https://mise.jdx.dev/installing-mise.html) or skip this step: the other targets run without mise when terraform, kubectl and helm are on PATH." >&2; exit 1; }
	mise install

.PHONY: preflight
preflight: ## Read-only checks: tools, AWS identity, quotas, Kubernetes version, IAM actions
	$(MISE) ./scripts/preflight.sh

.PHONY: init
init: ## Download the providers and modules recorded in the lock file
	$(MISE) terraform -chdir=terraform init

.PHONY: validate
validate: ## Check the Terraform formatting and configuration (no AWS access needed)
	$(MISE) terraform -chdir=terraform fmt -check
	$(MISE) terraform -chdir=terraform validate
	$(MISE) helm lint chart/ --set database.existingSecret=lint

.PHONY: plan
plan: ## Show what Terraform will create or change
	$(MISE) terraform -chdir=terraform plan

.PHONY: apply
apply: ## Create or update the infrastructure (Terraform asks for confirmation)
	$(MISE) terraform -chdir=terraform apply

.PHONY: build
build: ## Build the image and record its tag in .image-tag
	$(MISE) ./scripts/build.sh

.PHONY: push
push: ## Push the built image to ECR
	$(MISE) ./scripts/push.sh

.PHONY: deploy
deploy: ## Create the database Secret and install the Helm release
	$(MISE) ./scripts/deploy.sh

.PHONY: smoke-test
smoke-test: ## Upload, download, restart the pod, download again
	$(MISE) ./scripts/smoke-test.sh

.PHONY: template
template: ## Render the chart with the default values, to review the manifests
	$(MISE) helm template $(RELEASE) chart/ --namespace $(NAMESPACE) \
		--set image.repository=REPOSITORY --set image.tag=TAG --set database.existingSecret=$(RELEASE)-db

.PHONY: status
status: ## Show the pods, the volume claim and the service
	$(MISE) kubectl -n $(NAMESPACE) get pods,pvc,svc -o wide

.PHONY: logs
logs: ## Follow the application logs
	$(MISE) kubectl -n $(NAMESPACE) logs deployment/$(RELEASE) -f --all-containers=true

.PHONY: destroy
destroy: ## Uninstall the release, then destroy the infrastructure (asks for confirmation)
	$(MISE) ./scripts/destroy.sh

.PHONY: clean
clean: ## Remove the local kubeconfig and image tag
	rm -rf .kube .image-tag
