# Workloads on k3s

The `k3s-apps` Argo CD Application discovers each service's `app.yaml`. Keep shared image versions and settings in `k3s-apps/variables.yaml`. The Talos ingress and bridge endpoints live in the matching service directories under `apps/`.

Argo CD compares the `main` branch with BentoPDF, LittleLink, Antalos Docs, and Renovate through Rancher. Scope its credential to read access in `bentopdf`, `littlelink-pilot`, `docs`, and `renovate`, excluding Secrets. Keep automatic and manual deployment writes disabled for this Argo CD identity. The k3s operator manages [Renovate's bootstrap resources](/docs/admin-guide/renovate.md#prepare-k3s) and its sealed credential with the operator kubeconfig.

For a workload change, review and merge the Git revision, review the rendered diff in Argo CD, then apply the rendered manifests for that revision with an authorized k3s operator kubeconfig. Check the rollout and confirm the Application reports `Synced`. For rollback, revert the Git change and apply the rendered revert. Avoid pruning resources from a different application or namespace.

Keep the Rancher token in the `vegas26-k3s-web` cluster Secret in the Talos `argocd` namespace. Rotate it before its Rancher expiration and retain the same read-only namespace permissions.

## Workload placement and storage

BentoPDF, Antalos Docs, and LittleLink each run one serving replica per eligible k3s node. Confirm three ready endpoints on distinct nodes after a rollout or node recovery. The two phone bridge pods have separate host bindings and forward to the same k3s Services.

Use a replicated database for shared database state, NFS for shared files that need filesystem access, and S3-compatible storage for objects and backups. The three web workloads are stateless. Keep each embedded etcd member’s active data and its container runtime on local storage. Use a separate S3-compatible destination for [etcd snapshots](https://docs.k3s.io/cli/etcd-snapshot/) when configuring off-node recovery. Verify that a snapshot is present and that operators can access its credentials independently of the cluster.

For the phone nodes, size the local k3s image consistently on all members. Use 80% of the smallest available space on the Android backing filesystem, rounded down to whole GiB. Check the exact backing file, mounted loop device, and ext4 health before growing anything. If ext4 reports errors, schedule an offline check with an image backup. Take a fresh etcd snapshot and confirm quorum. Grow the sparse backing image, refresh loop capacity, then grow ext4 while it is mounted. Work on one member at a time and verify the member’s API and etcd readiness, kubelet filesystem capacity, and serving endpoints before continuing. Apply the same sizing policy to replacement nodes. [Linux ext4 online resizing](https://docs.kernel.org/admin-guide/ext4.html)

## Rancher registration

Use the Rancher-generated `cattle-cluster-agent` Deployment for normal cluster management. Where a temporary `cattle-cluster-agent-bootstrap` Deployment was used during registration, confirm that the managed agent is available and Rancher can read a downstream workload. To suspend the helper, remove its `management.cattle.io/scale-available` annotation and set its replicas to zero in the same change. The annotation causes Rancher to restore the replica count after a scale-only update. Check that the managed agent remains connected afterward.
