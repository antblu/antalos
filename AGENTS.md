# Repository environment

- Run repository commands from the repository root unless a project guide says otherwise.
- Kubernetes CLI: `/home/linuxbrew/.linuxbrew/bin/kubectl` (Homebrew-installed and not necessarily on `PATH`).
- Use `kubeconfig` for Talos and `~/.kube/k3s.yaml` for k3s. Pass the intended kubeconfig explicitly to `/home/linuxbrew/.linuxbrew/bin/kubectl`.
- `kubeconfig`, `talosconfig`, OpenTofu state, private-key backups, decrypted secrets, and rendered cloud-init are sensitive local or recovery material. Do not expose or add them to public documentation.

## Configuration ownership

- Keep Talos application resources in `apps/<service>/` and k3s workload resources in `k3s-apps/<service>/`. Both trees use `antblu/antalos` as their source of truth.
- Keep shared Kubernetes inputs under the `variables:` key in `apps/variables.yaml` for Talos and `k3s-apps/variables.yaml` for k3s. These inputs include hostnames, node names, chart versions, image tags, and volume sizes.
- Keep deployment image and chart pins in the owning tree's `variables.yaml`, shared application-build pins in `apps/variables.yaml`, and Debian workload pins in the owning Ansible project's `variables.yaml`. Add a supported Renovate annotation for each external workload version or image. See `docs/admin-guide/renovate.md` and `tools/check-renovate-coverage.mjs` for annotation formats and coverage rules. Native package, provider, and GitHub Action metadata must remain in the formats required by those tools.
- Talos and VM hardware/topology belong to the matching project under `infrastructure/opentofu/`.
- Debian guest packages and workloads belong to the matching project under `infrastructure/ansible/`.
- Home HAProxy guests are provisioned from `infrastructure/opentofu/haproxy/`; editing cloud-init does not update an existing guest automatically.
- Azure edge configuration uses `infrastructure/azure/variables.yaml` and its separate ignored secret input. Do not put VM or Azure settings in `apps/variables.yaml`.
- Keep documentation content in `docs/` and the Astro/Starlight implementation and navigation in `site/`. `k3s-apps/docs/` defines the documentation workload, and `apps/docs/` owns its Talos ingress.

## Infrastructure access

SSH aliases are configured in `~/.ssh/config`. Always use the aliases rather than copying IP addresses into commands.

### Servers

- `ssh proxmox`
  - Role: Proxmox VE hypervisor and cluster management.
  - Use for VM management, Proxmox diagnostics, and host logs.
- `ssh debian-left`
  - Role: General Debian application VM.
  - The OpenTofu source is `infrastructure/opentofu/lefttofu/` and the Ansible source is `infrastructure/ansible/leftansible/`.
  - The current playbook installs the base Docker host and copies the Caddy Compose project to `/opt/compose/caddy`; it does not start Caddy.
- `ssh debian-rtx`
  - Role: NVIDIA GPU compute server with an RTX 3060 12 GB.
  - Use for llama-swap, Speaches, NVIDIA runtime, and related AI inference diagnostics.
  - Ansible deploys its Compose project under `/opt/compose`.
- `ssh debian-arc`
  - Role: Intel GPU compute and media server with an Arc A310.
  - Use for Nextcloud Talk recording, Immich Machine Learning, Jellyfin, and Docling.
  - Ansible deploys its Compose project under `/opt/compose`.
- `ssh nas`
  - Role: TrueNAS storage server.
  - Use for storage, NFS, datasets, and backups.

### SSH and infrastructure safety

Read-only diagnostics are allowed without asking for permission.

Ask before:

- rebooting or shutting down a server;
- deleting data;
- destroying or recreating VMs;
- modifying storage;
- applying OpenTofu or Ansible changes with disruptive effects; or
- making potentially disruptive network changes.

Make durable VM workload changes in the owning OpenTofu or Ansible project. Changes made only on a guest can be overwritten by the next provisioning run.

### Vegas26 k3s phone nodes

- Keep all six Tailscale-connected Vegas26 phones on the same node configuration baseline, including software versions and shared Android host, Tailscale, k3s, and local storage settings. Preserve each phone's unique identity and any settings required by its assigned cluster role. Investigate and correct unintended configuration drift.
- Compare baseline RAM usage across all six phones using the same host-level metric and comparable sampling conditions. Subtract memory attributable to k3s workload pods on each phone, then investigate persistent outliers while accounting for expected differences between cluster roles.
- When changing node configuration or troubleshooting node health, verify bidirectional Tailscale reachability between all six phones, confirm each node is `Ready` and can reach the k3s API, and verify pod networking, cluster DNS, Service access, and any storage or ingress paths the node is expected to support. Confirm that each phone can perform its assigned role and run the workloads it is eligible to host.

## Argo CD rendering and application layout

- `infrastructure/argocd/app-of-apps.yaml` defines the Talos root Application for `apps/`. `apps/k3s-web/app.yaml` registers the separate `k3s-apps` root Application and its AppProject. In `RENDER_MODE=applications`, `yaml-envsubst` discovers each service's `app.yaml` under the selected root.
- Keep service resources with their owning cluster and service. BentoPDF, LittleLink, and Antalos Docs run from `k3s-apps/`. Their Talos ingress and bridge endpoint manifests stay under `apps/<service>/`. The phone bridge workloads live under `k3s-apps/bentopdf/`. Shared operators have their own service directories.
- In normal manifest mode, `yaml-envsubst` recursively renders YAML while excluding files named `app.yaml`, `values.yaml`, and `variables.yaml`.
- The renderer substitutes only placeholders declared in the variables file selected for the source tree. It deliberately preserves runtime shell variables and Argo CD references such as `$values`.
- Put `${VARIABLE_NAME}` references only in sources that actually pass through `yaml-envsubst`. Argo `directory` sources and Helm `values.yaml` files do not receive that substitution pass.
- Pass shared values needed by Helm through parameters or values in an env-substituted `app.yaml`. Keep application chart versions and container image tags in the owning tree's `variables.yaml`.
- Render `${...}` placeholders before applying manifests. For Talos, publish through the repository workflow and let Argo CD reconcile the branch declared by the Application. Update the owning source for durable repairs because automated pruning and self-healing can revert live-only fixes.
- For k3s, keep Argo CD read-only and leave workload auto-sync, prune, and self-heal disabled. Argo CD compares `main` with live resources through Rancher. Apply workload changes using a separate authorized k3s operator kubeconfig.
- For a k3s rollout, merge the Git change, review the rendered diff in Argo CD, and apply the rendered manifests from that revision. Verify workload readiness and confirm `Synced` and `Healthy` in Argo CD. For rollback, revert the Git change and apply the rendered revert. See [k3s operating instructions](k3s-apps/README.md).
- Keep each application's database, cache, storage, migration, certificate, and sealed credential manifests in that application's directory. Nested `chart/` and `manifests/` directories are allowed when the Application sources select them.
- Use `certificate.yaml` for service-owned TLS certificates and the `letsencrypt-prod` ClusterIssuer for trusted public TLS. A nested manifest source may keep that file in its selected manifest subdirectory.

## Secrets

- Commit Kubernetes credentials only as `SealedSecret` resources in the owning service tree. Preserve the exact Secret name, namespace, and key names expected by the workload.
- Store the Rancher credential for k3s drift checks in the Talos `argocd` namespace Secret `vegas26-k3s-web`. Limit it to read access in `bentopdf`, `docs`, `littlelink-pilot`, `renovate`, `uptime-kuma`, and `node-red`, with Secret access excluded. Rotate it before expiration and keep the token out of Git.
- Use the controller name `sealed-secrets-controller` in namespace `sealed-secrets` when sealing credentials for this repository.
- Preserve existing application encryption keys and integration credentials when restoring data; do not generate replacements unless rotation or a new installation is intended.
- The root `sealed-secrets-priv-key.yaml` is ignored recovery/bootstrap material, not an application manifest and never a file to commit.
- Debian VM credentials belong in the matching ignored/encrypted Ansible inputs. Azure credentials belong in `infrastructure/azure/secrets.yaml`. Neither belongs in `apps/variables.yaml`.

## Availability and rollout design

- Availability is service-specific. The current repository includes HA serving tiers, partially HA systems, and recovery-based singletons. Do not claim one-node-failure tolerance from replica count alone.
- For a new replicated stateless workload, prefer two replicas, required pod anti-affinity on `kubernetes.io/hostname`, and an appropriate PodDisruptionBudget when the product, eligible-node capacity, and dependencies support that design.
- For a Kubernetes Deployment, rollout settings belong under `spec.strategy`. `deploymentStrategy` is only correct when it is the field exposed by a selected Helm chart. A PodDisruptionBudget is a separate Kubernetes resource, not a field in a Deployment pod template.
- The common two-worker Deployment convention is `maxSurge: 0` and `maxUnavailable: 1`; do not copy it to StatefulSets, single-writer databases, operators, or charts without checking their supported update and failover model.
- Stateful applications require an explicit data replication, election/promotion, client-routing, and recovery design. Persistent storage or a second pod alone does not establish HA.
- Record singleton or shared-dependency limits honestly. Follow `docs/infrastructure/availability.md` and the service-specific infrastructure page when changing or documenting an availability contract.

## Deployment workflow

- Consult the application's official documentation and the repository's service-specific administrator guide before changing deployment topology or configuration.
- Respect the sync waves and hooks declared by each Application. Migrations that consume resources created during Sync must not be moved to PreSync.
- An uncommitted local edit is not a deployment input. Do not infer live state from source alone, or source state from a healthy workload.
- When deployment or troubleshooting is requested, keep evidence layers separate: rendered/committed source, Argo CD reconciliation, workload readiness, and the real authenticated or external user transaction.
- A LoadBalancer Service does not create DNS, firewall, NAT, or an application listener. A PersistentVolume does not create its external NFS export or object bucket.

## Style, changes, and validation

- Use block-style YAML for repository-authored Kubernetes and configuration YAML. Do not introduce flow mappings (`{...}`) or flow sequences (`[...]`) into those files. Embedded third-party/generated data, such as dashboard JSON, may retain its native syntax.
- Preserve unrelated working-tree changes. Do not stage or commit changes.
- Do not perform checks, validations, deployments, or live mutations unless the request is troubleshooting a bug or explicitly asks for them. Read-only repository inspection is allowed when needed to review or edit documentation.
- Do not edit application code when the task is limited to repository instructions or documentation.

## Documentation

- Antalos is a reusable template for people hosting their own application stack and VMs. Keep its handbook focused on that purpose; do not document the Emiliany store, its business workflows, accounts, or site-specific operations here.
- Emiliany store documentation belongs in `/home/antblu/Github/emiliany` and is published separately at `https://docs.emiliany.com`. Keep necessary environment-specific Emiliany inputs in `apps/variables.yaml`; retain operational resource references required by existing deployments without adding store-specific handbook content.
- Update the handbook when a change affects architecture, configuration ownership, deployment, operations, recovery, or user-visible behavior.
- Keep handbook content in `docs/` and add or update the corresponding navigation in `site/` when a new page must appear on `docs.antblu.net`.
- Documentation describes checked-in design unless it explicitly reports separately collected live evidence. Do not present a source review as current workload health.
