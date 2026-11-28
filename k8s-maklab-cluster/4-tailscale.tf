# Tailscale operator
resource "tailscale_oauth_client" "k8s_operator" {
  description = "Tailscale Kubernetes Operator"
  scopes      = ["devices:core", "auth_keys"]
  tags        = ["tag:k8s-operator", "tag:k8s"]
}

# Tailscale Doppler secrets
resource "doppler_config" "svc_tailscale" {
  project     = var.tunnel_config["doppler_project"]
  name        = "svc_tailscale"
  environment = "svc"
}

resource "doppler_secret" "tailscale_oauth_client_id" {
  project = var.tunnel_config["doppler_project"]
  config  = doppler_config.svc_tailscale.name
  name    = "TAILSCALE_OAUTH_CLIENT_ID"
  value   = tailscale_oauth_client.k8s_operator.id
}

resource "doppler_secret" "tailscale_oauth_client_secret" {
  project = var.tunnel_config["doppler_project"]
  config  = doppler_config.svc_tailscale.name
  name    = "TAILSCALE_OAUTH_CLIENT_SECRET"
  value   = tailscale_oauth_client.k8s_operator.key
}
