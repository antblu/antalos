# Workloads on k3s

The `k3s-apps` Argo CD Application discovers each service's `app.yaml`. Keep shared image versions and settings in `k3s-apps/variables.yaml`. The Talos ingress and bridge endpoints live in the matching service directories under `apps/`.

Argo CD compares the `main` branch with BentoPDF, LittleLink, Antalos Docs, Renovate, Uptime Kuma, and Node-RED through Rancher. Scope its credential to read access in `bentopdf`, `littlelink-pilot`, `docs`, `renovate`, `uptime-kuma`, and `node-red`, excluding Secrets. Keep automatic and manual deployment writes disabled for this Argo CD identity. Apply `k3s-apps/argocd-read-only/access.yaml` with the operator kubeconfig. Its role is bound only in the registered namespaces, where Argo CD lists the same resource kinds for its cluster cache. The k3s operator manages the resources in each application's `bootstrap/` directory, including SealedSecrets, with the operator kubeconfig.

For a workload change, review and merge the Git revision, review the rendered diff in Argo CD, then apply the rendered manifests for that revision with an authorized k3s operator kubeconfig. Check the rollout and confirm the Application reports `Synced`. For rollback, revert the Git change and apply the rendered revert. Avoid pruning resources from a different application or namespace.

Keep the Rancher token in the `vegas26-k3s-web` cluster Secret in the Talos `argocd` namespace. Rotate it before its Rancher expiration and retain the same read-only namespace permissions.

## Vegas26 phone nodes

Use three embedded-etcd servers for the control plane and three k3s agents for additional workload capacity. Run Flannel VXLAN over `tailscale0` on all six phones and enable Tailscale subnet-route acceptance. Use the same phone startup and policy-routing scripts across roles. Each phone has its own Tailscale address and Kubernetes node name. Set its pod source-routing rule from the PodCIDR Kubernetes assigns to that node.

The control-plane nodes are `vegas26-0`, `vegas26-1`, and `vegas26-2`. The phone bridges run on `vegas26-1` and `vegas26-2`. After replacing a bridge node, check its assigned PodCIDR and update its bridge source address in `variables.yaml` if the address changed. That value configures both the bridge listener's upstream source binding and the application NetworkPolicies.

When enrolling an agent, verify that it reaches the API over Tailscale, reports `Ready`, and can exchange pod traffic with an existing node in both directions. Check cluster DNS and Service routing from test pods before opening the node to workload scheduling. See [Vegas26 node requirements](../AGENTS.md#vegas26-k3s-phone-nodes).

Install `infrastructure/phone-k3s/wifi-reconnect.sh` as the executable Magisk boot script `/data/adb/service.d/97-vegas26-wifi-reconnect.sh` on all six phones. Run it once in the background for live activation. After 30 seconds without a Wi-Fi default route, the script wakes the phone and asks Android to scan for its saved networks. It retries about once a minute while Wi-Fi is enabled and the route is absent. Inspect recovery attempts with `logcat -d -s vegas26-wifi-reconnect`. The access point must be reachable and accept the saved network credentials for the phone to reconnect.

## Workload placement and storage

BentoPDF, Antalos Docs, and LittleLink each run two serving replicas on distinct k3s nodes. Confirm two ready endpoints on separate nodes after a rollout or node recovery. The two phone bridge pods have separate host bindings and forward to the same k3s Services. The three embedded etcd members require two votes for quorum.

Run CoreDNS with two replicas on separate nodes. The phone cluster bootstrap owns CoreDNS configuration outside the Argo CD workload tree.

Use a replicated database for shared database state, NFS for shared files that need filesystem access, and S3-compatible storage for objects and backups. The three web workloads are stateless. Keep each embedded etcd member’s active data and its container runtime on local storage. Use a separate S3-compatible destination for [etcd snapshots](https://docs.k3s.io/cli/etcd-snapshot/) when configuring off-node recovery. Verify that a snapshot is present and that operators can access its credentials independently of the cluster.

For the phone nodes, size the local k3s image consistently on all members. Use 80% of the smallest available space on the Android backing filesystem, rounded down to whole GiB. Check the exact backing file, mounted loop device, and ext4 health before growing anything. If ext4 reports errors, schedule an offline check with an image backup. Take a fresh etcd snapshot and confirm quorum. Grow the sparse backing image, refresh loop capacity, then grow ext4 while it is mounted. Work on one member at a time and verify the member’s API and etcd readiness, kubelet filesystem capacity, and serving endpoints before continuing. Apply the same sizing policy to replacement nodes. [Linux ext4 online resizing](https://docs.kernel.org/admin-guide/ext4.html)

## Rancher registration

Use the Rancher-generated `cattle-cluster-agent` Deployment for normal cluster management. Where a temporary `cattle-cluster-agent-bootstrap` Deployment was used during registration, confirm that the managed agent is available and Rancher can read a downstream workload. To suspend the helper, remove its `management.cattle.io/scale-available` annotation and set its replicas to zero in the same change. The annotation causes Rancher to restore the replica count after a scale-only update. Check that the managed agent remains connected afterward.

## NFS driver

Use the repository-pinned chart version and the post-renderer on every install or upgrade. The post-renderer uses Mike Farah yq v4 to bind the phone health endpoints directly to IPv4 loopback.

```bash
chart_version="$(sed -n 's/^  K3S_NFS_DRIVER_CHART_VERSION: //p' k3s-apps/variables.yaml)"
helm upgrade --install csi-driver-nfs csi-driver-nfs \
  --repo https://kubernetes-csi.github.io/csi-driver-nfs --version "$chart_version" \
  --kubeconfig "$HOME/.kube/k3s.yaml" --namespace kube-system \
  --post-renderer ./k3s-apps/nfs-driver/post-render.sh --wait
```

## Uptime Kuma and Node-RED cutover

The preparation revision keeps one Talos writer and zero k3s replicas per service. Talos keeps the public certificates, Authentik integration, and ingress rules. The phone bridge accepts the existing plaintext sites and uses mutual TLS for Kuma and Node-RED on the same external port. Only the Talos Traefik client can use the automation routes. The k3s NetworkPolicies permit the phone bridge source addresses on the application ports.

1. Verify all k3s nodes are ready. Install the NFS CSI chart using the pinned version and post-renderer below. Verify its node driver can mount the existing exports on every eligible phone with the application UID and protocol. Check the actual exports and mount permissions before stopping either Talos writer. Do not change NAS export permissions without approval.
2. Apply the namespaces and static PVs rendered with the k3s variables from each `bootstrap/` directory, then apply the shared read-only RBAC. Apply and verify the Node-RED SealedSecret and the phone bridge server SealedSecret from `bentopdf/bootstrap/`. Add `renovate`, `uptime-kuma`, and `node-red` to the Talos Argo CD cluster registration's namespace list while keeping cluster-wide access disabled. Reconcile the Talos bridge Services and transports. Review the k3s Apps in Argo CD and apply the rendered zero-replica manifests. Confirm both claims are bound. Render and apply the temporary `bootstrap/nfs-check.yaml` DaemonSets with the k3s operator kubeconfig. Confirm they are ready on every eligible phone, then delete the check DaemonSets. They only read the existing NFS state and use pod-local scratch space for the SQLite restore.
3. Apply the reviewed phone bridge config and Deployment for one phone at a time. Confirm the three existing sites still work through each phone. Test the private HAProxy listener on 18443 from Talos. Verify that the automation SNI endpoint on the phone requests a trusted client certificate and rejects a request without one. Verify the Talos client transport before switching ingress. Rotate both ends of the private bridge certificates and restart the bridge pods before the leaf certificates expire.
4. Preserve each app's state before stopping it. For Kuma, verify a fresh Litestream restore, preserve its separate upload files, and seed the backup export's `uploads` directory with those files under UID/GID 1006. The k3s pod restores SQLite from the existing backup and mounts that directory at `/app/data/upload`. For Node-RED, back up the complete existing `/data` tree, including flow credentials and encryption metadata, and confirm installed custom nodes work on ARM64.
5. Cut over one service at a time. Merge a revision that sets its replicas to zero in `apps/variables.yaml` and one in `k3s-apps/variables.yaml`. Wait for the Talos process, including Kuma's Litestream sidecar, to exit. Confirm the old writer is stopped before applying the reviewed one-replica k3s Deployment. Wait for readiness and inspect the recovered state. Leave the Talos manifests and retained volumes available for rollback.
6. Merge the ingress switch only after the k3s writer is ready. Set `NODE_RED_INGRESS_SERVICE` to `node-red-k3s-bridge` for Node-RED. For Kuma, set `UPTIME_KUMA_INGRESS_SERVICE` to `uptime-kuma-k3s-bridge`, `UPTIME_KUMA_INGRESS_SCHEME` to `https`, and `UPTIME_KUMA_INGRESS_TRANSPORT` to `k3s-automation-bridge`. Confirm the k3s Apps are `Synced` and `Healthy`. Check Kuma's published status page and asset, blocked public admin paths, authenticated dashboard, monitoring results and notification delivery. Check Node-RED's OIDC callback, authenticated editor, WebSocket and a representative flow. Keep the existing hostnames and client credentials.

For rollback, merge and apply a k3s scale-to-zero revision and verify that the phone process has exited before restoring the Talos replica count. Confirm the latest Kuma backup restores on Talos and copy back any upload changes. Restore the Talos ingress settings after the Talos writer is ready. Do not delete the shared exports during cutover or rollback.
