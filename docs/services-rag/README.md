---
title: RAG knowledge base for antblu.net Services
description: Import the Services assistant corpus into Open WebUI and connect the site chat to LiteLLM.
---

This package gives the public Services assistant answers about Anthony Bluemel’s infrastructure, SaaS replacement, web development, and e-commerce services. It covers package scope and pricing, application selection, operating costs, client ownership, handoff, and the project brief.

- `knowledge.jsonl` is the corpus. Each line is one UTF-8 JSON record with a stable `id`, `title`, example `questions`, answer `text`, and `source_urls`.
- `system-prompt.txt` sets the assistant’s role and rules for quotes, scope, and follow-up in the `legacy` fallback path (and serves as the baseline text for the Open WebUI `antblu-services-chat` profile prompt).

Use the published Services pages and site terms for package scope, pricing, and engagement terms. Use the Antalos handbook for reference architecture. Each record includes public URLs the assistant can cite.

## Use Open WebUI for the website chat

In `native` mode (`ANTBLU_CHAT_MODE: native`), the `antblu-services-chat` gateway accepts `POST /api/services-chat`, authenticates to Open WebUI as the dedicated `services-chat@antblu.net` user, opens a Socket.IO session on `/ws/socket.io/`, and starts a native chat run via `POST /api/chat/completions` against the `antblu-services-chat` model profile. Open WebUI runs model-requested knowledge tools (`query_knowledge_files`, `grep_knowledge_files`, `list_knowledge`/`search_knowledge_files`, `view_file`, `display_file`), calls Gemma 4 E4B through LiteLLM, and streams events back to the gateway. The gateway strips inline citation markers, resolves cited and tool-read public `antblu.net` and `docs.antblu.net` source URLs server-side, relays plain-text deltas and public source links to the browser, and keeps tool names, arguments, raw outputs, file IDs, internal chat IDs, and credentials off the wire. Visitors can use the project brief if chat is unavailable.

Run the importer from this directory with an Open WebUI account that can create and write knowledge bases:

```sh
python3 import-open-webui.py --email YOUR_OPEN_WEBUI_EMAIL
```

The importer prompts for a password, or you can set `OPEN_WEBUI_API_KEY` for an account with API keys enabled. It exports upload-ready text files with `--export DIRECTORY`. The corpus uses one file per record. Keep the knowledge base private and give the website's dedicated Open WebUI account read access to that collection. The endpoint signs in as that account and renews its session as needed.

### Open WebUI profile and permissions

Configure a dedicated `antblu-services-chat` workspace model profile rather than exposing the admin/internal assistant profile:

- **Base model and sampling**: bind `base_model_id` to `gemma-4-E4B-it-GGUF:UD-Q4_K_XL` with `params.function_calling: "native"`, `params.temperature: 0.1`, `params.max_tokens: 600`, `params.reasoning_effort: "none"`, and `params.custom_params.chat_template_kwargs.enable_thinking: false`.
- **Knowledge scope and built-in tools**: attach only the `Antblu Services` knowledge collection (`knowledge`), enable `meta.builtinTools.knowledge` plus capabilities `builtin_tools`, `citations`, `status_updates`, and `usage`, and disable all other `builtinTools` and capabilities (`memory`, `chats`, `files`, `notes`, `channels`, `web_search`, `image_generation`, `video_generation`, `code_interpreter`, `file_upload`, `file_context`, `vision`, `terminal`, `automations`, `tools`, `models`).
- **Additional Open WebUI tools and filters**: add approved `toolIds` or `defaultFilterIds` / `filterIds` on `antblu-services-chat` in Open WebUI when extending capabilities. The gateway caches `GET /api/models` metadata for 60 seconds and passes configured `tool_ids` and `filter_ids` on `POST /api/chat/completions`.
- **Shared public identity**: assign `services-chat@antblu.net` role `user`, disable `ui.memory` in user settings, and grant `read` access only to `Antblu Services`, `antblu-services-chat`, and `gemma-4-E4B-it-GGUF:UD-Q4_K_XL`. Keep global `user.permissions` restrictive (memories, notes, folders, channels, web search, image generation, code interpreter, calendar, API keys, direct tool servers, automations, webhooks, file/web uploads, and chat sharing/export/import disabled; `chat.temporary` enabled).
- **No reranker on RTX**: keep `rag.enable_hybrid_search` disabled and `rag.reranking_engine`, `rag.reranking_model`, and `rag.external_reranker_url` empty in Open WebUI so inference remains solely `Qwen/Qwen3-Embedding-0.6B:Q8_0` plus `unsloth/gemma-4-E4B-it-GGUF:UD-Q4_K_XL`.

### Session lifecycle, isolation, and limits

Both API replicas share one password-protected Redis instance (`antblu-services-chat-redis`). The API starts a one-hour visitor session (`__Host-services-chat` Secure, HttpOnly, SameSite=Strict cookie) on the first admitted question and stores a JSON object containing up to three recent successful turns plus an isolated `temporary:<origin_sid>:<uuid>` Open WebUI chat ID (kept under RESP2's 64 KiB read limit).

Each turn opens a fresh authenticated Engine.IO v4 / Socket.IO v5 connection and binds events exclusively by `temporary:...` session registration in Open WebUI's Redis store plus strict `(chat_id, message_id)` matching in the gateway. Temporary chats are never written to Open WebUI's PostgreSQL `chats` table and expire automatically after 24 hours in Open WebUI Redis; if an upstream temporary chat expires mid-session (HTTP 404), the gateway mints a new `temporary:...` ID and replays the visitor's recent Redis turns transparently. Browser disconnects or `Stop generating` aborts are detected on the HTTP socket and forwarded to `POST /api/v1/chats/{chat_id}/runs/cancel`.

The public TCP proxy path does not preserve the visitor IP, so the API enforces one in-flight question and 10 answer attempts per browser session per 10 minutes, plus a shared global limit of 60 answer attempts per minute. Restarting or replacing `antblu-services-chat-redis` resets counters and sessions. Redis is a single point of failure for this chat; the project brief remains available during an outage.

### Prepare the release and rollback

1. Seal a Secret named `antblu-services-chat-runtime` in namespace `antblu` with a `redis-password` key generated with `openssl rand -hex 32`. Use the `sealed-secrets-controller` in namespace `sealed-secrets` and save the SealedSecret under `apps/antblu/`.
2. Publish the Antalos manifests first and wait for Argo CD to report the API and Redis healthy. Then publish the portfolio image. The API starts a browser session on the first question.
3. Open the public Services page in a fresh browser and submit a pricing or multi-step lookup question. Confirm that text appears incrementally without internal tool metadata or citation brackets, that public source links appear at the end, and that follow-ups and the project brief fallback behave as expected.

After editing `apps/antblu/services-chat-config.yaml` (gateway `server.py` or `system-prompt.txt`), refresh the `antblu.net/services-chat-config-checksum` annotation in `apps/antblu/services-chat.yaml` so Argo CD rolls the API pods.

To roll back from native tool calling to the direct retrieval + LiteLLM path without changing Secrets, set `ANTBLU_CHAT_MODE: legacy` in `apps/variables.yaml` and reconcile `antblu`. In `legacy` mode, `server.py` queries `/api/v1/retrieval/query/collection` using `OPEN_WEBUI_KNOWLEDGE_ID` and streams directly from `LITELLM_URL` / `LITELLM_MODEL`. The Redis session parser reads both `native` objects and `legacy` question lists during mode transitions.

## Use the existing llama.cpp models directly

Use the model IDs from the checked-in llama-swap configuration when calling that router directly. If you use a gateway, use its configured model IDs.

| Role | Configured llama-swap model ID | Route |
| --- | --- | --- |
| Embedding | `Qwen/Qwen3-Embedding-0.6B:Q8_0` | `POST /v1/embeddings` |
| Chat | `unsloth/gemma-4-E4B-it-GGUF:UD-Q4_K_XL` | `POST /v1/chat/completions` |

Routes above are relative to the server origin. A client configured with a base URL ending in `/v1` should append only the remaining route. Use the model IDs your endpoint exposes. [llama.cpp server API](https://github.com/ggml-org/llama.cpp/blob/master/tools/server/README.md) · [llama-swap routes](https://github.com/mostlygeek/llama-swap)

1. **Index.** Parse one record per line and embed its title, example questions, and answer as one text block. Send these through the embeddings route as `input` with the embedding `model`. Store the vector with the complete record and keep source URLs as metadata. Rebuild the vectors if the embedding model or input format changes.
2. **Retrieve.** Embed the visitor’s question using the same model and apply any query formatting that model requires. For a short follow-up like “What about HA?”, include enough conversation context to make the query stand on its own. Start by passing up to four relevant vector matches and their source URLs to chat.
3. **Answer.** Send the supplied system prompt, the visitor question, and the retrieved evidence with its source URLs to the chat model. Keep the evidence in a delimited data block outside the system instructions. When retrieval returns no relevant evidence, let the assistant direct the visitor to the project brief for confirmation.

The Services browser can call a site backend that holds the inference credentials, runs retrieval, and returns the answer. Keep that backend restricted to this corpus and keep client runbooks, credentials, and infrastructure configuration outside the public index.

## Maintain the corpus

Update the relevant records when the public site changes its prices, package scope, catalog, handoff, or contact flow. Reindex new and changed record IDs and remove retired IDs from the index.

| Example visitor question | Expected answer behavior |
| --- | --- |
| How much is one server? | Give the Standard planning range of $2,000 to $3,750 USD and explain that hosting and project-specific scope affect total cost. |
| How much is a landing page or a multi-page business site? | Give the $625 Landing Page and $2,500 Business Website starting prices in USD. Explain the page scope and link to Web Development. |
| What will I pay to build an online store? | Give the $2,500 Standard and $10,000 Custom starting prices in USD. Note that advanced projects can exceed $25,000 and explain the separate operating costs. |
| How much does it cost to set up one application? | Give the Simple planning range of $500 to $1,500 USD for a standalone application and explain when integration or validation calls for a higher tier. |
| What does it cost to run a VPS each month? | Give the illustrative $30 to $300 USD monthly compute allowance and explain the additional workload costs. |
| Can I compare my SaaS costs with self-hosting? | Link to the calculator and explain how to use the company’s own bills over one, three, or five years. |
| Can I host this in my account and keep the code? | Confirm client control of the account and project code. Link to the handoff page. |
| Will HA guarantee zero downtime? | Explain the relevant failure domains and ask which workflow must stay available. Leave commitments to the project agreement. |
| Can you migrate our files and finish next week? | Explain what needs scoping for migration and send the requested date to Anthony via the project brief. |
| What happens if something breaks after handoff? | Explain the designated operator, recovery instructions, and training. Direct questions about on-call or ongoing support to Anthony. |
| I’m ready. Can you book me in? | Link to the project brief and explain that the visitor sends it from their email app. |
