# k8s-maklab-cluster

Terraform for the k3d cluster on the Mac (`jmak-lab`). The cluster itself is
created out of band with `k3d`; this module manages the host settings it runs
on and the manifests that sit on top of it.

Run from the Mac (`ssh lab`) — `make` wraps every command in
`doppler run --project devops --config ci`.

| Target | Does |
| --- | --- |
| `make init` | providers + HCP backend |
| `make plan` | pending changes |
| `make apply` | apply (after reading the plan) |
| `make validate` | provider schema check, no backend |
| `make check` | `fmt` + `validate` + clean `git diff` |

## Layout

| File | Contents |
| --- | --- |
| `1-host.tf` | Mac-side: OrbStack VM memory/swap, OrbStack watchdog LaunchAgent, k3s addon skips (CoreDNS, Traefik) |
| `2-k8s.tf` | CoreDNS ConfigMap, HPA, Deployment, PDB |
| `3-eso.tf` | External Secrets operator + the Doppler `ClusterSecretStore` |
| `4-managed_services.tf` | managed-service namespaces/secrets plumbing |
| `5-gitops.tf` | Argo CD app-of-apps (`argocd_app-of-apps/`) |
| `6-tailscale.tf` | Tailscale operator + ACL wiring |
| `k3d-cluster.yaml` | k3d cluster definition used out of band |
| `scripts/` | `orbstack-watchdog.sh` + its LaunchAgent plist |
| `helm/` | Argo CD values rendered into the cluster |

<!-- BEGINNING OF PRE-COMMIT-TERRAFORM DOCS HOOK -->
<!-- END OF PRE-COMMIT-TERRAFORM DOCS HOOK -->
