# Argo CD
resource "helm_release" "argocd" {
  namespace        = "argocd"
  create_namespace = true

  name       = "argo-cd"
  chart      = "argo-cd"
  repository = "https://argoproj.github.io/argo-helm"
  values     = [file("${path.module}/assets/helm/argocd-values.yaml")]
}

# Argo CD apps
locals {
  gitops = merge(var.gitops_config, {
    clusterName      = var.cluster_config["name"]
    accessTeamDomain = var.ACCESS_TEAM_DOMAIN
  })
}

resource "kubectl_manifest" "services" {
  yaml_body = templatefile("${path.module}/assets/argocd/services.yml",
    merge(local.gitops, { path = local.gitops["services_path"] })
  )
  force_new  = true
  depends_on = [helm_release.argocd]
}

resource "kubectl_manifest" "apps" {
  yaml_body = templatefile("${path.module}/assets/argocd/apps.yml",
    merge(local.gitops, { path = local.gitops["apps_path"] })
  )
  force_new  = true
  depends_on = [kubectl_manifest.services]
}

# GitHub webhook
data "doppler_secrets" "svc_argocd" {
  project = var.tunnel_config["doppler_project"]
  config  = "svc_argocd"
}

resource "github_repository_webhook" "argocd" {
  repository = "gke_GitOps"
  events     = ["push"]
  configuration {
    url          = "https://argocd.maklab.net/api/webhook"
    content_type = "json"
    insecure_ssl = false
    secret       = data.doppler_secrets.svc_argocd.map["WEBHOOK_GITHUB_SECRET"]
  }
  depends_on = [helm_release.argocd]
}
