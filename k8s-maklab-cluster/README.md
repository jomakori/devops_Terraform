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
| `1-k8s.tf` | Host bootstrap (OrbStack VM memory/swap, k3s addon skips, watchdog) + CoreDNS ConfigMap/HPA/Deployment/PDB |
| `2-eso.tf` | External Secrets operator + the Doppler `ClusterSecretStore` |
| `3-managed-services.tf` | Argo CD install + app-of-apps + GitHub webhook |
| `4-tailscale.tf` | Tailscale operator + Doppler secrets |
| `assets/k3d-cluster.yaml` | k3d cluster definition used out of band |
| `assets/helm/` | Argo CD Helm values |
| `assets/scripts/` | `orbstack-watchdog.sh` + its LaunchAgent plist + README |
| `assets/argocd/` | Argo CD app-of-apps manifests (`apps.yml`, `services.yml`) |

<!-- BEGINNING OF PRE-COMMIT-TERRAFORM DOCS HOOK -->
<!-- END OF PRE-COMMIT-TERRAFORM DOCS HOOK -->
