---
title: "Renovate · Operate"
description: "Operate the stateless Renovate CronJob using the antblu-renovate GitHub App."
---

<nav class="guide-switcher" aria-label="Renovate guide sections"><a href="/user-guide/renovate/">Use</a><a href="/infrastructure/renovate/">Architecture</a><a aria-current="page" href="/admin-guide/renovate/">Operate</a></nav>

## Configuration and credentials

The service lives in `k3s-apps/renovate/`. Shared inputs in `k3s-apps/variables.yaml` select the image, hourly schedule (`17 * * * *`, UTC), target node, GitHub App ID `5033067`, and installation ID `163769372`. The App is `antblu-renovate`. To change which repositories it discovers, update the GitHub App installation's repository access.

The `renovate-github-app` SealedSecret supplies `private-key.pem`. The mounted config signs a short-lived JWT and exchanges it for an installation token at the start of each pod. Neither token nor private key belongs in shared variables. Preserve the Sealed Secrets recovery key using the existing cluster recovery procedure.

For credential rotation, seal the replacement PEM from a protected local path with the k3s controller. Run these commands from the repository root in Bash.

```bash
(
  set -euo pipefail
  sealed=$(mktemp)
  trap 'rm -f "$sealed"' EXIT
  /home/linuxbrew/.linuxbrew/bin/kubectl --kubeconfig "$HOME/.kube/k3s.yaml" \
    -n renovate create secret generic renovate-github-app \
    --from-file=private-key.pem=/secure/path/app-private-key.pem \
    --dry-run=client -o json |
    /home/linuxbrew/.linuxbrew/bin/kubeseal --kubeconfig "$HOME/.kube/k3s.yaml" \
      --controller-name sealed-secrets-controller \
      --controller-namespace sealed-secrets --format yaml > "$sealed"
  install -m 644 "$sealed" k3s-apps/renovate/bootstrap/sealed-secret.yaml
)
```

Publish the reviewed change, apply the sealed credential with the k3s operator kubeconfig, and verify that a new run authenticates successfully before revoking the previous GitHub key.

### Dependency coverage and version ownership

Kubernetes deployment versions belong in the owning tree's `variables.yaml`. Shared application-build versions belong in `apps/variables.yaml`. Debian workload versions belong in the matching Ansible project's `variables.yaml`; `site.yml` loads those files alongside operational inputs in `vars/main.yml`. Homelable has its own `homelable/variables.yaml`. Keep credentials in the existing protected vaults.

The custom managers read these version files. Put an annotation immediately above each upstream version, with optional metadata in the order shown:

```yaml
variables:
  # renovate: datasource=helm depName=authentik registryUrl=https://charts.goauthentik.io
  AUTHENTIK_CHART_VERSION: 2026.8.3
```

For separate image tags, use `# renovate: datasource=docker depName=IMAGE_REPOSITORY`. For complete `repository:tag` values, use `# renovate-image: depName=IMAGE_REPOSITORY`. `registryUrl`, `versioning`, `extractVersion`, and `depType` are optional scalar-annotation fields. Quoted values are supported. Use the actual image repository consumed by the workload, including registry names.

All external application Helm chart versions and image tags are covered, including build bases and the Argo CD yq/CMP helper images. Both Argo CD self-management parameters and the OpenTofu bootstrap read the helper versions from `apps/variables.yaml`; the unrendered Helm values file has empty image placeholders. Invoice Ninja's local chart also receives image pins through Application parameters rather than versioned defaults. Its chart's own `Chart.yaml` version is local metadata, not an external chart dependency.

The Kubernetes and Argo CD managers explicitly scan repository YAML. Native managers continue tracking package manifests/lockfiles, GitHub Actions, and OpenTofu providers. Those tools require literal dependency metadata in their own formats; they cannot all consume YAML variables. Protocol selections, persisted runtime metadata, schema versions, and operator-controlled configuration revisions are not upstream release pins. VM operating-system image URLs/checksums and Terraform version contracts remain in their existing OpenTofu projects; this workload-image coverage check does not claim automated OS image upgrades.

Antalos limits routine Renovate dependency update pull requests to major and minor releases and disables standalone lockfile maintenance. Renovate can still open a security PR for a fixable GitHub vulnerability alert, including a patch or lockfile-only fix. This requires the GitHub dependency graph, Dependabot alerts, and GitHub App access to those alerts.

Docker versioning retains image flavor suffixes. Medusa, Mautic, and Intel PyTorch use custom versioning to recognize their tag formats. Zammad and Jellyfin track only `major.minor` image tags. The coverage check verifies that a newer release line is eligible and that patch and build tags are filtered out. Open WebUI is restricted to unprefixed numeric tags. Use image tags for deployments. Mutable tags, including Odoo’s `19.0` tag and channels such as `main`, `latest`, and `OIDC`, can resolve to different image contents over time.

Nextcloud add-on releases use the Nextcloud app-store datasource and track release versions without archive checksum pins. Review compatibility with the deployed Nextcloud release when upgrading. Odoo OCA revisions select the mutable `19.0` release branches without Git commit digest pins. Renovate keeps these refs within the Odoo 19 release line; changing Odoo major versions requires coordinated compatibility and migration review. Medusa's shared release version is tracked in addition to its native npm dependencies; keep those versions aligned. SuiteCRM's image tag is tracked without a digest pin; preserve its [coordinated upgrade procedure](/admin-guide/suitecrm/) and release-archive checksum.

The `Renovate dependency coverage` workflow validates `renovate.json` and runs `tools/check-renovate-coverage.mjs` inside the selected Renovate image. It uses Renovate's real regex extractor, rejects untracked workload version variables and literal image pins outside version files, checks every external chart reference, and verifies OCA branch and SuiteCRM tag extraction. It reads only Git-visible paths, excluding ignored credentials. Run the same checks locally from the repository root:

```bash
renovate_tag="$(sed -n 's/^  RENOVATE_IMAGE_TAG: //p' k3s-apps/variables.yaml)"
docker run --rm --volume "$PWD:/workspace:ro" --workdir /workspace \
  --entrypoint renovate-config-validator "ghcr.io/renovatebot/renovate:$renovate_tag" renovate.json
docker run --rm --volume "$PWD:/workspace:ro" --workdir /workspace \
  --entrypoint node "ghcr.io/renovatebot/renovate:$renovate_tag" tools/check-renovate-coverage.mjs
```

Extraction proves discovery, not upstream registry access or PR creation. Check the Dependency Dashboard for lookup failures and rate-limited updates. In particular, a private/custom image without readable tags needs package visibility or read permissions fixed before Renovate can propose an update. No configuration can guarantee a PR for an upstream release that has not been published to the configured datasource.

## Deploy and verify

### Prepare k3s

If k3s needs a Sealed Secrets controller, publish the controller pin and values as a bootstrap-only change first, while Talos still runs Renovate. Install the controller from that reviewed revision with the k3s operator kubeconfig.

```bash
chart_version="$(sed -n 's/^  K3S_SEALED_SECRETS_CHART_VERSION: //p' k3s-apps/variables.yaml)"
helm upgrade --install sealed-secrets sealed-secrets \
  --repo https://bitnami.github.io/sealed-secrets --version "$chart_version" \
  --kubeconfig "$HOME/.kube/k3s.yaml" --namespace sealed-secrets --create-namespace \
  --values k3s-apps/sealed-secrets/values.yaml --wait
```

Back up the k3s controller's sealing keys using the [Sealed Secrets recovery procedure](/admin-guide/secrets/) with the k3s kubeconfig. Seal the existing GitHub App PEM using the command above and include the encrypted file in the cutover revision. If the PEM is available only in Talos, pipe the existing Secret through `kubeseal` as shown below. Keep shell tracing disabled.

```bash
(
  set -euo pipefail
  sealed=$(mktemp)
  trap 'rm -f "$sealed"' EXIT
  /home/linuxbrew/.linuxbrew/bin/kubectl --kubeconfig kubeconfig \
    -n renovate get secret renovate-github-app -o json |
    jq -e 'select(.data["private-key.pem"] | length > 0)
           | {apiVersion, kind, metadata: {name: .metadata.name, namespace: .metadata.namespace},
              type, data: {"private-key.pem": .data["private-key.pem"]}}' |
    /home/linuxbrew/.linuxbrew/bin/kubeseal --kubeconfig "$HOME/.kube/k3s.yaml" \
      --controller-name sealed-secrets-controller \
      --controller-namespace sealed-secrets --format yaml > "$sealed"
  install -m 644 "$sealed" k3s-apps/renovate/bootstrap/sealed-secret.yaml
)
```

### Cut over from Talos

1. Merge the cutover revision with the k3s-sealed credential. Apply `k3s-apps/renovate/bootstrap/namespace.yaml`, `priority-class.yaml`, and `sealed-secret.yaml` from that revision, in that order, with the k3s operator kubeconfig. Wait for the SealedSecret's `Synced` condition in the `renovate` namespace before applying the CronJob.
2. Apply `k3s-apps/argocd-read-only/access.yaml` with the k3s operator kubeconfig. Add `renovate` to the registration's `namespaces` field in the Talos `argocd` namespace. Keep cluster-scoped resources and Secret access disabled. Review the ConfigMap and CronJob diff for `k3s-renovate` in Argo CD and confirm the image, schedule, and node selector contain resolved values.
3. Wait for the Talos root Application to remove the old `renovate` Application. If the Talos CronJob remains, suspend it with the Talos kubeconfig. Wait for all Talos Renovate Jobs, including any manually started Jobs, to finish before enabling the k3s schedule.
4. Apply the reviewed ConfigMap and CronJob rendered by Argo CD for the cutover revision using the k3s operator kubeconfig. Confirm `k3s-renovate` reports `Synced` and `Healthy`. Check the first completed k3s Job and its logs for GitHub authentication and repository processing. An eligible repository that needs onboarding or a dependency update should show a pull request from `antblu-renovate[bot]`.
5. After verification, remove any orphaned Talos Renovate resources through the approved operator workflow. Preserve the GitHub App key for rollback and recovery.

To roll back, suspend the k3s CronJob and wait for its active Jobs to finish before reverting the cutover revision. Let the Talos root Application restore its child. If the old Talos CronJob survived the cutover and is still suspended, resume it after reconciliation. Verify that a Talos Job authenticates, then remove the retired k3s workload through the k3s operator workflow.

For an immediate run, first ensure no scheduled or manual Job is active. Manual Jobs bypass the CronJob's overlap guard. The following command can create GitHub branches, issues, and pull requests:

```bash
/home/linuxbrew/.linuxbrew/bin/kubectl --kubeconfig "$HOME/.kube/k3s.yaml" \
  -n renovate create job --from=cronjob/renovate renovate-manual-$(date +%s)
```

## Maintenance and failure handling

- Placement follows `RENOVATE_NODE`. To move future runs to another eligible k3s node, change the input and apply the rendered CronJob. Existing Jobs keep their original pod template.
- If config loading fails with `fetch failed`, probe DNS and HTTPS to `api.github.com` from the target phone using the Renovate image and UID 8000. The credential-free `GET /` endpoint is sufficient to check connectivity before testing GitHub App authentication.
- GitHub App authentication failures: verify the private key belongs to the configured App, the installation remains active, and the App has the [upstream required permissions](https://docs.renovatebot.com/modules/platform/github/#running-as-a-github-app). Do not log keys, JWTs, or installation tokens.
- Missing repositories: review installation access, archived/fork handling, and repository Renovate configuration. New repositories use the normal onboarding flow.
- Failed or timed-out runs: inspect Job events and logs. Debug logging is enabled to expose repository-level failures such as lockfile errors. The Job permits one retry and has a total 50-minute deadline, below the one-hour installation-token lifetime. Increasing that deadline requires token-refresh support; split repository batches if runs outgrow the budget.
- pnpm release-age failures: the documentation workspace enforces a 1,440-minute minimum release age. The `site/package.json` Renovate rule waits one day and uses strict internal filtering before generating updates. Keep those settings aligned. If a recently merged lockfile already contains younger packages, lockfile generation can still fail until those entries age out. Inspect the rejected versions and their publication timestamps; allow the gate to expire rather than disabling it or adding broad exclusions. Exit code `7` with `ERR_PNPM_MINIMUM_RELEASE_AGE_VIOLATION` is a repository lockfile failure, not a Kubernetes scheduling or GitHub authentication failure. Failed Job pods remain terminal; recovery is demonstrated by a subsequent successful Job.
- A failed target node delays runs until the node recovers or an operator changes the placement. The next run rebuilds temporary clones and cache.
- Suspend routine runs by setting `spec.suspend: true` in the CronJob source, publishing it, and applying the rendered change. Allow active Jobs to finish separately.

Successful Job history is limited to one and failed history to three, with finished Jobs eligible for cleanup after 24 hours. Capture needed diagnostics before cleanup.

This page describes repository configuration, not live deployment evidence. See [Renovate's hosting guidance](https://docs.renovatebot.com/getting-started/running/) for the hourly CLI execution model.
