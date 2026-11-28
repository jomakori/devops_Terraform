/*
  ┌──────────────────────────────────────────────────────────────────────────┐
  │ Host bootstrap — OrbStack VM + k3d node side effects (Mac only)          │
  │ Every resource here no-ops on a CI runner (no orb/docker/launchctl).     │
  └──────────────────────────────────────────────────────────────────────────┘
 */

# OrbStack watchdog — restarts OrbStack when its auto-updater stops the VM to
# swap the app bundle and does not start it again (which takes the k3d cluster
# down with it). Installed into ~/Library/LaunchAgents and run every 60s.
#
# Like terraform_data.orbstack_vm_memory, this is a Mac-only side effect: CI
# runners have no launchctl user session, so the local-exec no-ops there. It
# takes effect only when applied from the Mac.
#
# The script refuses to start OrbStack unless the external data volume is
# mounted and data.img.raw is present — an unmounted volume leaves an empty
# directory at the configured data_dir, which OrbStack would initialise as a
# blank data image. See scripts/README.md for the data_dir + Full Disk Access
# prerequisites, which cannot be automated.
resource "terraform_data" "orbstack_watchdog" {
  # triggers_replace (NOT input): provisioners only run on creation, so file
  # changes must force a replacement or the installed copy silently drifts.
  triggers_replace = {
    script_sha256 = filesha256("${path.module}/scripts/orbstack-watchdog.sh")
    plist_sha256  = filesha256("${path.module}/scripts/net.maklab.orbstack-watchdog.plist")
  }

  provisioner "local-exec" {
    command = <<-EOT
      set -e
      if ! command -v launchctl >/dev/null 2>&1; then
        echo "no launchctl — skipping OrbStack watchdog install (expected on CI runners)"
        exit 0
      fi
      mkdir -p "$HOME/.local/bin" "$HOME/Library/LaunchAgents"
      install -m 755 "${path.module}/scripts/orbstack-watchdog.sh" "$HOME/.local/bin/orbstack-watchdog.sh"
      cp "${path.module}/scripts/net.maklab.orbstack-watchdog.plist" "$HOME/Library/LaunchAgents/"
      launchctl bootout "gui/$(id -u)/net.maklab.orbstack-watchdog" 2>/dev/null || true
      launchctl bootstrap "gui/$(id -u)" "$HOME/Library/LaunchAgents/net.maklab.orbstack-watchdog.plist"
      echo "OrbStack watchdog installed and loaded"
    EOT
  }
}


# The k3d cluster itself (jmak-lab, `k3d create --image ghcr.io/jomakori/k3s-iscsi`)
# is bootstrapped out of band on the Mac: the SneakyBugs/k3d provider shells out
# to the `k3d` CLI on refresh, which CI runners lack and cannot see the Mac's
# OrbStack docker anyway. Nothing below creates or destroys the cluster — only
# the host settings and the in-cluster manifests on top of it.

# OrbStack VM memory — the host the k3d cluster runs on. The 4 k3d node
# containers advertise the VM's full RAM as allocatable (each ~16GB), so the
# scheduler sees 64GB of claims over a 16GB VM and over-commits it ~2:1 — the
# root cause of the recurring CoreDNS OOM cascade (Committed_AS 27.9GB vs
# CommitLimit 25.7GB, MemFree ~137MB at 01:53Z flares).
#
# Enforced via orb config set, which lives on the Mac — the local-exec guard
# makes this a no-op on CI runners (no `orb` binary there), and takes effect
# only when applied from the Mac (the cluster's home). Takes effect on the next
# OrbStack restart; raising it does NOT restart OrbStack by itself.
#
# Also provisions a disk-backed swapfile inside the VM so the cluster can
# commit past RAM before OOM (zram alone is RAM-backed compression, not
# capacity). Idempotent: skips if the swapfile already exists. OrbStack boots
# do NOT auto-swapon fstab entries, so a oneshot systemd service
# (swapfile-swapon.service) guarantees re-activation on every restart.

# OrbStack VM memory — the host the k3d cluster runs on. The 4 k3d node
# containers advertise the VM's full RAM as allocatable (each ~16GB), so the
# scheduler sees 64GB of claims over a 16GB VM and over-commits it ~2:1 — the
# root cause of the recurring CoreDNS OOM cascade (Committed_AS 27.9GB vs
# CommitLimit 25.7GB, MemFree ~137MB at 01:53Z flares).
#
# Enforced via orb config set, which lives on the Mac — the local-exec guard
# makes this a no-op on CI runners (no `orb` binary there), and takes effect
# only when applied from the Mac (the cluster's home). Takes effect on the next
# OrbStack restart; raising it does NOT restart OrbStack by itself.
#
# Also provisions a disk-backed swapfile inside the VM so the cluster can
# commit past RAM before OOM (zram alone is RAM-backed compression, not
# capacity). Idempotent: skips if the swapfile already exists. OrbStack boots
# do NOT auto-swapon fstab entries, so a oneshot systemd service
# (swapfile-swapon.service) guarantees re-activation on every restart.
resource "terraform_data" "orbstack_vm_memory" {
  # triggers_replace (NOT input): terraform_data provisioners only run on
  # resource creation. `input` treats value changes as an in-place update and
  # silently skips the local-exec — the swapfile/memory would drift. Any value
  # change here = replacement = provisioner re-runs. (An ephemeral object can
  # hold both, but keeping the trigger block single-purpose avoids surprises.)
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

        # OrbStack boots do NOT auto-swapon fstab entries (swap unit type
        # unsupported in its systemd). Install a oneshot service so the
        # swapfile survives every restart. Idempotent.
        $SUDO tee /etc/systemd/system/swapfile-swapon.service >/dev/null <<'\''UNIT'\''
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

# CoreDNS settings

## cache cluster.local, resource bounds, node-spread, HPA, and PDB for reliable DNS

## Stop k3s reverting the Corefile on restart (Mac-only; no-op on CI)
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

## Remove the k3s-bundled Traefik ingress controller (Mac-only; no-op on CI)
##
## Traefik was never a Terraform resource -- it ships as a bundled k3s addon, so a
## server restart re-created it from /var/lib/rancher/k3s/server/manifests/traefik.yaml
## and re-applied the HelmChart CR even after the controller was deleted by hand.
## Ingress is istio (VirtualServices behind the Cloudflare tunnel); there is no
## IngressClass or Ingress that needs Traefik.

## Remove the k3s-bundled Traefik ingress controller (Mac-only; no-op on CI)
##
## Traefik was never a Terraform resource -- it ships as a bundled k3s addon, so a
## server restart re-created it from /var/lib/rancher/k3s/server/manifests/traefik.yaml
## and re-applied the HelmChart CR even after the controller was deleted by hand.
## Ingress is istio (VirtualServices behind the Cloudflare tunnel); there is no
## IngressClass or Ingress that needs Traefik.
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

## Auto-scale CoreDNS based on load
