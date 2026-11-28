# OrbStack VM sizing
resource "terraform_data" "orbstack_vm_memory" {
  triggers_replace = {
    memory_mib   = var.orbstack_memory_mib
    swapfile_mib = var.orbstack_swapfile_mib
  }

  provisioner "local-exec" {
    command = <<-EOT
      set -e
      if ! command -v orb >/dev/null 2>&1; then
        echo "orb CLI not found on PATH — Skipping OrbStack VM memory/swap enforcement (expected on CI runners)"
        exit 0
      fi
      current="$(orb config get memory_mib 2>/dev/null || echo unknown)"
      echo "OrbStack VM memory: ${var.orbstack_memory_mib} MiB (was: $current) — effective after OrbStack restart"
      orb config set memory_mib "${var.orbstack_memory_mib}"

      echo "Ensuring ${var.orbstack_swapfile_mib} MiB swapfile in VM..."
      orb run sh -c '
        set -e
        SUDO=""
        if [ "$(id -u)" -ne 0 ]; then SUDO="sudo"; fi
        if $SUDO [ -f /swapfile ]; then
          actual=$($SUDO stat -c %s /swapfile 2>/dev/null || echo 0)
          if [ "$actual" -ge $(( ${var.orbstack_swapfile_mib} * 1024 * 1024 )) ]; then
            echo "/swapfile exists at ${var.orbstack_swapfile_mib} MiB or larger — OK"
          else
            echo "/swapfile too small ($actual bytes) — recreating"
            $SUDO swapoff /swapfile 2>/dev/null || true
            $SUDO rm -f /swapfile
            $SUDO fallocate -l ${var.orbstack_swapfile_mib}M /swapfile || $SUDO dd if=/dev/zero of=/swapfile bs=1M count=${var.orbstack_swapfile_mib} status=none
            $SUDO chmod 600 /swapfile
            $SUDO mkswap /swapfile >/dev/null
          fi
        else
          $SUDO fallocate -l ${var.orbstack_swapfile_mib}M /swapfile || $SUDO dd if=/dev/zero of=/swapfile bs=1M count=${var.orbstack_swapfile_mib} status=none
          $SUDO chmod 600 /swapfile
          $SUDO mkswap /swapfile >/dev/null
          echo "/swapfile created (${var.orbstack_swapfile_mib} MiB)"
        fi

        if ! $SUDO swapon --show | grep -q "^/swapfile"; then
          $SUDO swapon /swapfile
          echo "/swapfile activated"
        else
          echo "/swapfile already active"
        fi
        $SUDO grep -q "^/swapfile" /etc/fstab || echo "/swapfile none swap sw 0 0" | $SUDO tee -a /etc/fstab >/dev/null

        $SUDO tee /etc/systemd/system/swapfile-swapon.service >/dev/null <<'UNIT'
[Unit]
Description=Enable OrbStack VM disk-backed swapfile (/swapfile)
After=local-fs.target
ConditionPathExists=/swapfile

[Service]
Type=oneshot
ExecStart=/bin/sh -c "swapon /swapfile 2>/dev/null || true"
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
UNIT
        $SUDO systemctl daemon-reload
        $SUDO systemctl enable swapfile-swapon.service >/dev/null 2>&1
        if ! $SUDO systemctl is-active --quiet swapfile-swapon.service; then
          $SUDO systemctl start swapfile-swapon.service
        fi
        echo "swapfile boot-service ensured: swapfile-swapon.service ($($SUDO systemctl is-active swapfile-swapon.service))"
      '
    EOT
  }
}

# k3s addon skips
resource "terraform_data" "k3s_skip_bundled_coredns" {
  provisioner "local-exec" {
    command = <<-EOT
      set -e
      node="k3d-maklab-cluster-server-0"
      if ! command -v docker >/dev/null 2>&1 || ! docker inspect "$node" >/dev/null 2>&1; then
        echo "$node not reachable via docker — Skipping k3s coredns.yaml.skip (expected on CI runners)"
        exit 0
      fi
      docker exec "$node" touch /var/lib/rancher/k3s/server/manifests/coredns.yaml.skip
      echo "k3s bundled coredns manifest disabled on $node"
    EOT
  }
}

resource "terraform_data" "k3s_disable_bundled_traefik" {
  provisioner "local-exec" {
    command = <<-EOT
      set -e
      node="k3d-maklab-cluster-server-0"
      if ! command -v docker >/dev/null 2>&1 || ! docker inspect "$node" >/dev/null 2>&1; then
        echo "$node not reachable via docker — Skipping traefik addon removal (expected on CI runners)"
        exit 0
      fi
      docker exec "$node" rm -f /var/lib/rancher/k3s/server/manifests/traefik.yaml
      docker exec "$node" touch /var/lib/rancher/k3s/server/manifests/traefik.yaml.skip
      echo "k3s bundled traefik addon disabled on $node"
    EOT
  }
}

# OrbStack watchdog
resource "terraform_data" "orbstack_watchdog" {
  triggers_replace = {
    script_sha256 = filesha256("${path.module}/assets/scripts/orbstack-watchdog.sh")
    plist_sha256  = filesha256("${path.module}/assets/scripts/net.maklab.orbstack-watchdog.plist")
  }

  provisioner "local-exec" {
    command = <<-EOT
      set -e
      if ! command -v launchctl >/dev/null 2>&1; then
        echo "no launchctl — skipping OrbStack watchdog install (expected on CI runners)"
        exit 0
      fi
      mkdir -p "$HOME/.local/bin" "$HOME/Library/LaunchAgents"
      install -m 755 "${path.module}/assets/scripts/orbstack-watchdog.sh" "$HOME/.local/bin/orbstack-watchdog.sh"
      cp "${path.module}/assets/scripts/net.maklab.orbstack-watchdog.plist" "$HOME/Library/LaunchAgents/"
      launchctl bootout "gui/$(id -u)/net.maklab.orbstack-watchdog" 2>/dev/null || true
      launchctl bootstrap "gui/$(id -u)" "$HOME/Library/LaunchAgents/net.maklab.orbstack-watchdog.plist"
      echo "OrbStack watchdog installed and loaded"
    EOT
  }
}

# CoreDNS
resource "kubectl_manifest" "coredns_config" {
  yaml_body = <<YAML
apiVersion: v1
kind: ConfigMap
metadata:
  name: coredns
  namespace: kube-system
data:
  Corefile: |
    .:53 {
        log
        errors
        health {
           lameduck 5s
        }
        ready
        kubernetes cluster.local in-addr.arpa ip6.arpa {
           pods insecure
           fallthrough in-addr.arpa ip6.arpa
           ttl 30
        }
        hosts /etc/coredns/NodeHosts {
           ttl 60
           reload 15s
           fallthrough
        }
        prometheus :9153
        import /etc/coredns/custom/*.override
        forward . /etc/resolv.conf {
           max_concurrent 1000
           health_check 5s domain google.com
        }
        cache 30
        loop
        reload
        loadbalance
    }
    import /etc/coredns/custom/*.server
YAML

}

resource "kubectl_manifest" "coredns_hpa" {
  yaml_body = <<YAML
apiVersion: autoscaling/v2
kind: HorizontalPodAutoscaler
metadata:
  name: coredns
  namespace: kube-system
spec:
  scaleTargetRef:
    apiVersion: apps/v1
    kind: Deployment
    name: coredns
  minReplicas: 2
  maxReplicas: 6
  metrics:
    - type: Resource
      resource:
        name: cpu
        target:
          type: Utilization
          averageUtilization: 70
    - type: Resource
      resource:
        name: memory
        target:
          type: Utilization
          averageUtilization: 80
YAML

  depends_on = [kubectl_manifest.coredns_config]
}

resource "kubectl_manifest" "coredns_deployment" {
  yaml_body = <<YAML
apiVersion: apps/v1
kind: Deployment
metadata:
  name: coredns
  namespace: kube-system
spec:
  template:
    spec:
      affinity:
        podAntiAffinity:
          preferredDuringSchedulingIgnoredDuringExecution:
          - weight: 100
            podAffinityTerm:
              labelSelector:
                matchLabels:
                  k8s-app: kube-dns
              topologyKey: kubernetes.io/hostname
      containers:
      - name: coredns
        resources:
          requests:
            cpu: 100m
            memory: 70Mi
          limits:
            cpu: 200m
            memory: 150Mi
YAML

  depends_on = [kubectl_manifest.coredns_config]
}

resource "kubectl_manifest" "coredns_pdb" {
  yaml_body = <<YAML
apiVersion: policy/v1
kind: PodDisruptionBudget
metadata:
  name: coredns-pdb
  namespace: kube-system
spec:
  minAvailable: 1
  selector:
    matchLabels:
      k8s-app: kube-dns
YAML

  depends_on = [kubectl_manifest.coredns_deployment]
}
