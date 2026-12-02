# Workloads on k3s

The `k3s-apps` Argo CD Application discovers each service's `app.yaml`. Keep shared image versions and settings in `k3s-apps/variables.yaml`. The Talos ingress and bridge endpoints live in the matching service directories under `apps/`.

Argo CD compares the `main` branch with BentoPDF, LittleLink, Antalos Docs, and Renovate through Rancher. Scope its credential to read access in `bentopdf`, `littlelink-pilot`, `docs`, and `renovate`, excluding Secrets. Keep automatic and manual deployment writes disabled for this Argo CD identity. The k3s operator manages [Renovate's bootstrap resources](/docs/admin-guide/renovate.md#prepare-k3s) and its sealed credential with the operator kubeconfig.

For a workload change, review and merge the Git revision, review the rendered diff in Argo CD, then apply the rendered manifests for that revision with an authorized k3s operator kubeconfig. Check the rollout and confirm the Application reports `Synced`. For rollback, revert the Git change and apply the rendered revert. Avoid pruning resources from a different application or namespace.

Keep the Rancher token in the `vegas26-k3s-web` cluster Secret in the Talos `argocd` namespace. Rotate it before its Rancher expiration and retain the same read-only namespace permissions.
