---
title: "LiteLLM · Use"
description: "Get a model alias and virtual key, then send a test request through LiteLLM."
---

<nav class="guide-switcher" aria-label="LiteLLM guide sections"><a aria-current="page" href="/user-guide/litellm/">Use</a><a href="/infrastructure/litellm/">Architecture</a><a href="/admin-guide/litellm/">Operate</a></nav>

LiteLLM is the shared API gateway for language-model providers. Applications call a consistent API while administrators choose upstream models, create scoped virtual keys, and manage access. Installing the gateway does not supply a model or a provider account; those must be configured after deployment.

## Access

Open [litellm.antblu.net](https://litellm.antblu.net) or use the address your administrator gave you. Ask your administrator for access if you need an account or role.

## Send an API request

1. Ask an administrator for the gateway API base URL, an allowed model alias, and a virtual key scoped to your application.

2. Configure your client’s compatible API base URL as `https://<litellm-host>/v1`. Store its key using your application’s credential mechanism.

3. Send a small request before enabling long jobs or streaming. Use the model alias registered in this gateway, which may differ from the provider’s original model name.

4. Treat authentication failures, budget limits, and upstream availability as separate conditions. Record request identifiers when asking an administrator to investigate.

For ChatGPT subscription access, ask for an explicit subscription model grant on your virtual key and call `/v1/responses` with `subscription/<model-id>`. The model picker shows the configured aliases. The wildcard accepts those model IDs and numbered GPT or Codex models newer than 6.1, subject to the linked account's access.

For prompt-cache affinity on ChatGPT subscription routes, reuse the same `prompt_cache_key` for requests with the same long prompt prefix. Use an opaque key of 1–64 printable ASCII characters with no leading or trailing spaces. Check `usage.input_tokens_details.cached_tokens` in the response to see how many input tokens the upstream cache reused.

On `/v1/chat/completions` and `/v1/responses`, sending the same short request with the same virtual key can return the previous response from LiteLLM for five minutes by default. Repeating the latest message in a growing conversation changes the request. To request a fresh answer without storing it in the response cache, send `Cache-Control: no-cache, no-store`. [LiteLLM cache controls](https://docs.litellm.ai/docs/proxy/caching_controls#cache-control-request-header)

## Get help

Include the model alias, endpoint, time, and redacted error. A rejected key, an unavailable model, and an exhausted provider limit need different fixes. Do not share your API key.

## During an interruption

The API gateway and individual model providers can fail independently. Report the model and error, and check whether a failed request already produced a result before resubmitting it.

See [expected failure behavior and recovery](/infrastructure/litellm/#availability-and-failure-behavior).

## Official documentation

Use the [official LiteLLM documentation](https://docs.litellm.ai/docs/) for your installed version. Ask your administrator which optional features are enabled.

See the [architecture](/infrastructure/litellm/) or [deployment guide](/admin-guide/litellm/).
