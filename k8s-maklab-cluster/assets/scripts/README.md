# Host setup for the maklab k3d cluster

The cluster is defined in [`../k3d-cluster.yaml`](../k3d-cluster.yaml) and created
with `k3d cluster create --config k8s-maklab-cluster/assets/k3d-cluster.yaml`. This directory
holds host-side parts the cluster depends on that Kubernetes cannot express.

## OrbStack data lives on the external SSD

OrbStack's image/container/volume/k3s data lives in a single sparse disk image on the
external APFS volume, via the `data_dir` key in `~/.orbstack/vmconfig.json`:

```json
{
  "memory_mib": 53248,
  "rosetta": false,
  "ssh.expose_port": true,
  "data_dir": "/Volumes/maklab-ssd/orbstack-data"
}
```

Edit the JSON while OrbStack is stopped, then start it. Requirements:

- **The volume must be APFS.**
- **OrbStack needs Full Disk Access** (TCC) to open the external volume.

To roll back, remove `data_dir` and start OrbStack again.

## Watchdog

[`orbstack-watchdog.sh`](orbstack-watchdog.sh) installs to
`~/.local/bin/orbstack-watchdog.sh`, run every 60s by
[`net.maklab.orbstack-watchdog.plist`](net.maklab.orbstack-watchdog.plist) in
`~/Library/LaunchAgents/`. It restarts OrbStack when its auto-updater stops the VM
without restarting it.

Installation is owned by `terraform_data.orbstack_watchdog` in
[`../../1-k8s.tf`](../../1-k8s.tf).

It refuses to start OrbStack unless the data volume is mounted and `data.img.raw` is
present and plausibly sized.

Pause around a manual OrbStack stop:

```sh
touch ~/.orbstack-watchdog-pause     # pause
rm ~/.orbstack-watchdog-pause        # resume
```

Manual install, if Terraform cannot be applied from the Mac:

```sh
install -m 755 k8s-maklab-cluster/assets/scripts/orbstack-watchdog.sh ~/.local/bin/orbstack-watchdog.sh
cp k8s-maklab-cluster/assets/scripts/net.maklab.orbstack-watchdog.plist ~/Library/LaunchAgents/
launchctl bootout gui/$(id -u)/net.maklab.orbstack-watchdog 2>/dev/null
launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/net.maklab.orbstack-watchdog.plist
```

## Verifying the data location

```sh
lsof "/Volumes/maklab-ssd/orbstack-data/data.img.raw" | head
stat -f '%Sm' ~/Library/Group\ Containers/HUAQ24HBR6.dev.orbstack/data/data.img.raw
kubectl get nodes
```
