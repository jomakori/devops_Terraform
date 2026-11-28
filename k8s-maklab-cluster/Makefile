# Terraform wrapper for k8s-maklab-cluster — run from the Mac via Doppler

DOPPLER_RUN := doppler run --project devops --config ci --

.PHONY: init plan apply fmt validate check

init: ## download providers, wire the HCP backend
	$(DOPPLER_RUN) terraform init

plan: ## what would change
	$(DOPPLER_RUN) terraform plan

apply: ## apply (read the plan first)
	$(DOPPLER_RUN) terraform apply

fmt: ## canonical formatting
	terraform fmt -recursive

validate: ## provider schema check, no backend needed
	terraform init -backend=false -input=false >/dev/null
	terraform validate

check: fmt validate ## pre-PR gate
	git diff --exit-code
