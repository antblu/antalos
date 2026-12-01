---
title: "LiteLLM · Operate"
description: "Deploy LiteLLM, configure upstream models, and issue scoped keys."
---

<nav class="guide-switcher" aria-label="LiteLLM guide sections"><a href="/user-guide/litellm/">Use</a><a href="/infrastructure/litellm/">Architecture</a><a aria-current="page" href="/admin-guide/litellm/">Operate</a></nav>

Use `apps/litellm/` with the [shared deployment workflow](/admin-guide/deploy-an-application/) to render manifests, prepare credentials, and reconcile the Application.

## 1. Prepare dependencies and inputs

1. Prepare CNPG, OpenEBS, NFS CSI (`LITELLM_NFS_SHARE` owned by `1012:1012`), ingress, and capacity for the RTX Sentinel. Set `LITELLM_*` variables.

2. Reseal `litellm-db-app`, `litellm-app`, `litellm-redis`, `litellm-model-discovery`, and `litellm-chatgpt-auth`. The discovery Secret contains the API key used to read the configured OpenAI-compatible endpoint. Keep the master key restricted to administration and preserve the salt key across upgrades.

3. Respect the sync waves: Secrets at -5, database at -3, Redis/config at -1, a single migration Sync hook at 1, proxies at 2, then model discovery at 3 and 4. Do not turn on concurrent schema migration in the proxies.

## 2. Reconcile the application

Push the reviewed manifests and variables to the branch Argo CD tracks. Let the root app-of-apps discover the Application and run its hooks in order. Keep unresolved templates out of direct Kubernetes applies.

From the repository root, inspect the Application and its namespace:

```bash title="Inspect deployment state"
/home/linuxbrew/.linuxbrew/bin/kubectl --kubeconfig kubeconfig \
  -n argocd get application litellm

/home/linuxbrew/.linuxbrew/bin/kubectl --kubeconfig kubeconfig \
  -n litellm get pods,svc,pvc
```

Confirm the expected Git revision synced and the required workloads are ready. Wait for any initialization or migration Jobs to finish, then test the service.

## 3. Complete identity and first access

The checked-in deployment uses the credentials in `litellm-app` for its `/ui` administration page; it does not configure OIDC. Use `ui-username` and `ui-password` through private Secret access. If adding SSO later, follow LiteLLM’s documentation for the deployed edition and keep machine API requests able to authenticate with their virtual keys. An interactive ingress login must not intercept `/v1` API calls.

## 4. Connect and operate the service

1. Maintain the reusable `llama-cpp` and `speaches` provider credentials in LiteLLM. Their API bases and keys must match the corresponding discovery variables and sealed discovery keys.

2. The `litellm-model-discovery` and `litellm-speaches-model-discovery` CronJobs poll their respective upstream `/v1/models` endpoints every two minutes. For each previously unseen upstream ID they call LiteLLM's supported `POST /model/new` management API, use the final path component as the public name, and route the deployment as `openai/<upstream-id>` through the matching reusable credential. The complete upstream ID and source API base are retained in discovery metadata and form the reconciliation identity. Neither job updates or deletes existing models; this prevents a temporary upstream outage or a naming collision from destroying manually managed configuration.

3. Create a limited virtual key for Open WebUI or another consumer and run a small request with it.

4. Establish a PostgreSQL backup and restore procedure. Restart proxies after changing mounted startup configuration that is not dynamically reloaded.

## 5. ChatGPT subscription authentication (`chatgpt/`)

`litellm-chatgpt` runs as a single-replica (`Recreate`, `--num_workers 1`) deployment with `CHATGPT_TOKEN_DIR=/tokens/chatgpt` backed by the `litellm-chatgpt-tokens` NFS PVC (`1012:1012`). An initContainer seeds `/tokens/chatgpt/auth.json` from the `litellm-chatgpt-auth` Secret only when the file does not already exist on the PVC, preserving refreshed tokens across restarts and upgrades.

### Initial authentication and manual reauthentication

1. Authenticate locally using LiteLLM's native device-code authenticator and seal the resulting `auth.json` into `apps/litellm/chatgpt-auth-secret.yaml`:

```bash
# Initial auth (or use --seal-only if ~/.config/litellm/chatgpt/auth.json already exists)
python3 apps/litellm/tools/auth-chatgpt.py

# Manual reauthentication if authorization is revoked or refresh fails
python3 apps/litellm/tools/auth-chatgpt.py --reauth
```

2. Commit and push `apps/litellm/chatgpt-auth-secret.yaml` for Argo CD reconciliation.
3. After a manual reauthentication, clear the stale `auth.json` from the PVC and restart `litellm-chatgpt` so the initContainer seeds the new token:

```bash
python3 apps/litellm/tools/auth-chatgpt.py --seal-only --refresh-pod
```

### Virtual keys, rate limits, and API usage

- In `/ui`, create a Virtual Key scoped to `chatgpt-subscription` (or `chatgpt/gpt-6.1-sol` / `chatgpt/gpt-6-luna`).
- Configure **RPM** and **TPM** rate limits on the Virtual Key; do **not** rely on monetary budget limits, as subscription-backed models do not bill per-token API spend.
- Configure clients with:
  - `OPENAI_BASE_URL=https://litellm.antblu.net/v1`
  - `OPENAI_API_KEY=<virtual-key>`
  - `OPENAI_MODEL=chatgpt-subscription`
- Run smoke tests with `OPENAI_API_KEY=<virtual-key> python3 apps/litellm/tools/test-chatgpt-api.py`.
- **Provider notes:** The ChatGPT subscription backend rejects token-limit fields (`max_tokens`, `max_output_tokens`, `max_completion_tokens`) and `metadata` (LiteLLM strips them), requires `input` on `/v1/responses` to be a list of messages, and only serves models enabled for your ChatGPT plan (for example `gpt-6.1-sol` and `gpt-6-luna`).

### Rollback

To remove the ChatGPT subscription integration, remove `chatgpt-subscription`, `chatgpt/gpt-6.1-sol`, and `chatgpt/gpt-6-luna` from `apps/litellm/config.yaml`, delete `apps/litellm/chatgpt-proxy.yaml`, `apps/litellm/chatgpt-auth-secret.yaml`, and `apps/litellm/storage.yaml`, and let Argo CD prune the resources.

## Availability before maintenance

**HA design for a single data-worker loss, conditional on healthy control-plane, Sentinel communication, and upstream providers.**

Proxy updates retain one pod. A single Sync hook runs the schema migration before new proxies start; migration failure intentionally blocks rollout. Backward-incompatible schema changes may still require a maintenance window.

Record a real API request during primary loss, verify returned-member roles and all Sentinel peer connections, and establish a database backup with the original salt key. Provider/network availability needs its own assessment.

Review [failure behavior](/infrastructure/litellm/#availability-and-failure-behavior) before maintenance. If the service uses replication or quorum, confirm data has resynchronized and voting capacity has recovered.

## 5. Maintain and recover

PostgreSQL stores model configuration, keys, and administration state. Preserve the original `litellm-app` salt key to decrypt stored provider credentials. Redis state is asynchronous; the configuration does not declare an off-cluster PostgreSQL backup.

Read the target version’s release notes and record a recovery point before upgrading. If the release migrates a database schema, plan how to restore the database before rolling back the image. See [routine operations](/admin-guide/operations/) and [disaster recovery](/admin-guide/disaster-recovery/).

## Troubleshooting

If rollout is blocked, inspect `litellm-migrations` before the proxy logs. A Redis `MasterNotFoundError` requires checking all Sentinel endpoints and authentication. A working UI with failing requests usually needs model/provider, permission, quota, or upstream investigation.

For discovery failures, inspect the latest Job created by `litellm-model-discovery` or `litellm-speaches-model-discovery`. The shared controller fails closed when an upstream response is malformed, when either endpoint is unavailable, or when the running LiteLLM OpenAPI schema no longer advertises `GET /v2/model/info` and `POST /model/new`. Existing LiteLLM models remain untouched. A model-name collision is intentionally treated as already managed; resolve the conflicting deployment manually if its route is wrong.

For ChatGPT subscription errors (`ChatGPT refresh token failed, re-login required`, `Failed to write ChatGPT auth file`, or `There are no healthy deployments for this model`), inspect `deploy/litellm-chatgpt` logs, verify `/tokens/chatgpt/auth.json` is writable by UID `1012` on the NFS export, and reauthenticate with `python3 apps/litellm/tools/auth-chatgpt.py --reauth` followed by `--refresh-pod` after Argo CD reconciles the SealedSecret.

## Manifest and upstream reference

- [`app.yaml`](https://github.com/antblu/antalos/blob/main/apps/litellm/app.yaml)
- [`availability.yaml`](https://github.com/antblu/antalos/blob/main/apps/litellm/availability.yaml)
- [`certificate.yaml`](https://github.com/antblu/antalos/blob/main/apps/litellm/certificate.yaml)
- [`chatgpt-auth-secret.yaml`](https://github.com/antblu/antalos/blob/main/apps/litellm/chatgpt-auth-secret.yaml)
- [`chatgpt-proxy.yaml`](https://github.com/antblu/antalos/blob/main/apps/litellm/chatgpt-proxy.yaml)
- [`config.yaml`](https://github.com/antblu/antalos/blob/main/apps/litellm/config.yaml)
- [`database.yaml`](https://github.com/antblu/antalos/blob/main/apps/litellm/database.yaml)
- [`deployment.yaml`](https://github.com/antblu/antalos/blob/main/apps/litellm/deployment.yaml)
- [`migration.yaml`](https://github.com/antblu/antalos/blob/main/apps/litellm/migration.yaml)
- [`model-discovery.yaml`](https://github.com/antblu/antalos/blob/main/apps/litellm/model-discovery.yaml)
- [`redis.yaml`](https://github.com/antblu/antalos/blob/main/apps/litellm/redis.yaml)
- [`secrets.yaml`](https://github.com/antblu/antalos/blob/main/apps/litellm/secrets.yaml)
- [`storage.yaml`](https://github.com/antblu/antalos/blob/main/apps/litellm/storage.yaml)

[Official LiteLLM documentation](https://docs.litellm.ai/docs/).
