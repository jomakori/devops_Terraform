# Terraform for the k3d maklab cluster (k8s-maklab-cluster/).
#
# Run from the Mac (ssh lab). The host-side resources — OrbStack memory/swap,
# the OrbStack watchdog LaunchAgent, the k3s addon skips — only take effect
# where orb/docker/launchctl exist; on a CI runner they no-op by design.
#
# Secrets come from Doppler: project `devops`, config `ci` (TF_VAR_* + the
# Cloudflare/Doppler tokens). Nothing else is needed on the shell.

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
