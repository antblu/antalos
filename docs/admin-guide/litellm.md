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

### Prompt caching

LiteLLM adds prompt-cache checkpoints automatically for supported Claude deployments using the Anthropic API or Amazon Bedrock. Checkpoint placement follows LiteLLM's defaults and respects client-supplied checkpoints. Cache eligibility and lifetime depend on the upstream provider and model. [LiteLLM prompt-cache checkpoints](https://docs.litellm.ai/docs/tutorials/prompt_caching#automatic-checkpoints-for-claude-models)

After rollout, send two requests to the same model with the same long prompt prefix within the upstream cache lifetime. Include `Cache-Control: no-cache, no-store` so both requests reach the provider. For Claude, inspect `usage.cache_read_input_tokens` on `/v1/messages` or `usage.prompt_tokens_details.cached_tokens` on `/v1/chat/completions`. For ChatGPT subscription routes, reuse a `prompt_cache_key` and inspect `usage.input_tokens_details.cached_tokens` on `/v1/responses`. In a stream, inspect the usage on the `response.completed` event. [LiteLLM prompt-cache usage](https://docs.litellm.ai/docs/completion/prompt_caching)

For requests from the `screenshots` key to Sol, Terra, or Luna, LiteLLM supplies a stable prompt cache key by virtual key, endpoint, and model when the caller omits one. The upstream model determines cache hits.

### Exact-match response caching

LiteLLM stores responses for eligible Chat Completions and Responses requests in the existing Redis Sentinel deployment. Both gateway replicas share the cache, and entries are scoped to the authenticated key and endpoint. The default TTL is 300 seconds. LiteLLM 1.112.0 skips requests with more than four conversation messages or items. [LiteLLM response caching](https://docs.litellm.ai/docs/proxy/caching) · [Redis Sentinel configuration](https://docs.litellm.ai/docs/proxy/caching_redis#redis-sentinel)

After rollout, send the same short non-streaming request twice with the same virtual key and no cache-control overrides. Check that the second response includes `x-litellm-cache-key` and that its request log records a cache hit. An administrator can use `/cache/ping` to check the Redis connection separately. [LiteLLM cache verification](https://docs.litellm.ai/docs/proxy/caching#step-4-test-it)

## 5. ChatGPT subscription authentication (`chatgpt/`)

`litellm-chatgpt` is a single-replica internal Responses adapter with a `Recreate` rollout. It mounts the `litellm-chatgpt-tokens` NFS PVC at `/tokens/chatgpt` as UID and GID `1012`. The adapter uses the Codex device-code login and requires room to create a temporary file beside `auth.json` for atomic refresh. It accepts up to four concurrent requests and bodies up to 4 MiB. An initContainer seeds `/tokens/chatgpt/auth.json` from the `litellm-chatgpt-auth` Secret only when the file does not already exist on the PVC, preserving refreshed tokens across restarts and upgrades.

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

The adapter uses the one saved OAuth login for these requests. Confirm that the account's terms and workspace settings allow that use before enabling it. For a personal subscription, keep access with the account holder. OpenAI documents per-user ChatGPT authorization for its Sign in with ChatGPT integration and user credential forwarding for managed Codex gateways. [OpenAI Terms of Use](https://openai.com/policies/row-terms-of-use/) · [Sign in with ChatGPT](https://developers.openai.com/siwc/token-sharing-open-source) · [Codex gateway authentication](https://learn.chatgpt.com/docs/enterprise/connect-to-a-gateway)

1. As a proxy administrator, add the subscription aliases explicitly to an existing or new virtual key's **Models** selection. Keys with broad access such as **All Proxy Models** still require an explicit subscription grant. If the key has a team, its existing team permissions also apply.
2. For dynamic access, include `subscription/gpt-*` and `subscription/codex-*` as needed in the `models` field of `POST /key/update` or `POST /key/generate`. For discovery, choose between `chatgpt-subscription` (defaults to GPT-6.2 Sol), `chatgpt/gpt-6.2-sol`, `chatgpt/gpt-6.1-terra`, `chatgpt/gpt-6.2-astra`, and `chatgpt/gpt-6-luna`. Configure RPM and TPM on the virtual key to limit subscription use.
3. Use `POST /v1/responses` with a message-list `input`. The four explicit IDs are allowed by the gateway. Wildcards also accept numbered GPT or Codex models newer than 6.1, subject to the linked account's access. Other models at or below 6.1 and IDs without a recognized version are blocked.

For the `screenshots` key, a GPT-6.2 Sol request falls back in this order.

1. `chatgpt/gpt-6.1-terra`
2. `openrouter/moonshotai/kimi-k3.1-pro`
3. `deepinfra/deepseek-ai/DeepSeek-V4.1-Flash-1017`
4. `chatgpt/gpt-6-luna`
5. `gemma-4-E4B-it-GGUF:UD-Q4_K_XL`

A request that starts later in the chain can use the models after its starting point. LiteLLM skips models the key lacks permission to use. OpenRouter and DeepInfra receive the request body when LiteLLM tries those routes.

For a smoke test, port-forward the adapter with `/home/linuxbrew/.linuxbrew/bin/kubectl --kubeconfig kubeconfig -n litellm port-forward svc/litellm-chatgpt 14000:4000`. Load the internal adapter key into `LITELLM_CHATGPT_PROXY_KEY` and a virtual key with the matching subscription wildcard grant into `LITELLM_SUBSCRIPTION_KEY` using private credential access. Set `SUBSCRIPTION_MODEL` to a concrete model enabled for the account, such as `gpt-6.2-sol` if available, and use the same model on both paths.

```bash
smoke_responses() {
  jq -n --arg model "$3" '{model: $model, input: [{role: "user", content: "Reply with exactly OK."}], stream: true}' |
    curl --fail-with-body --silent --show-error --no-buffer "$1/responses" \
      -H "Authorization: Bearer $2" -H 'Content-Type: application/json' --data-binary @-
}

smoke_responses http://127.0.0.1:14000/v1 "$LITELLM_CHATGPT_PROXY_KEY" "$SUBSCRIPTION_MODEL"
smoke_responses https://litellm.antblu.net/v1 "$LITELLM_SUBSCRIPTION_KEY" "subscription/$SUBSCRIPTION_MODEL"
```

Check both streams for `response.completed` and verify the selected deployment in the gateway logs. Repeat the primary request with a key without a subscription grant and expect HTTP 403.

### Rollback

To restore the dedicated LiteLLM backend, revert the adapter change in Git and let Argo CD reconcile it. Preserve the token claim and sealed OAuth credentials across the rollout.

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

If the gateway reports a connection failure to `litellm-chatgpt.litellm.svc.cluster.local:4000`, check the proxy pod's readiness, restart count, last termination reason, and the Service's EndpointSlice. An `OOMKilled` termination can leave the Service without a ready endpoint while the single replica restarts. The adapter requests `32Mi` of memory and has a `128Mi` limit. If OOM kills recur, compare startup and request-time memory usage with the container limit and worker capacity before adjusting the Deployment.

If the adapter reports that the ChatGPT OAuth session is unavailable, inspect `deploy/litellm-chatgpt` logs, verify `/tokens/chatgpt/auth.json` and its parent directory are writable by UID `1012` on the NFS export, and reauthenticate with `python3 apps/litellm/tools/auth-chatgpt.py --reauth` followed by `--refresh-pod` after Argo CD reconciles the SealedSecret.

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
