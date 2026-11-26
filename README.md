# Registering and invoking an external agent through Databricks Unity Gateway

A reproducible, step-by-step test of two ways to bring an **external agent** (hosted outside
Databricks, here on Azure App Service) under Unity Gateway governance:

| | Track A: **agent service** | Track B: **model provider service + model service** |
|---|---|---|
| UC securable | `AGENT_SERVICE` (Beta) | `MODEL_PROVIDER_SERVICE` (provider type `CUSTOM`) + `MODEL_SERVICE` |
| Register | Yes | Yes |
| Discover in Catalog Explorer / Unity Gateway | Yes (Unity Gateway > Agents) | Yes (Unity Gateway > Providers / Models) |
| UC grants | Yes | Yes |
| **Invoke through Unity Gateway** | **No** - no route exists | **Yes** - Chat Completions and Responses |
| Rate limits | No (`not yet supported`) | **Yes** - HTTP 429 when exceeded |
| Service policies (guardrails) | No (`not yet supported`; UI offers only ABAC grant/row/column policies) | **Yes** - custom SQL policy blocked a request before it reached the agent |
| Inference table | No | **Yes** - every call logged, incl. 429s |
| Workaround for invoking | Call the backing UC connection directly (`http_request()`), no gateway features | n/a |

**Bottom line.** Agent services are a **registry** today (discover + grant). To actually
*invoke and govern* an external agent through Unity Gateway, register it as a **custom model
provider service** and wrap it in a **model service**. This works for any agent that speaks
an API format the gateway understands (OpenAI Chat Completions / Responses, Anthropic Messages,
Gemini). The gateway treats the agent as a "model": no A2A, no agent-card discovery.

Tested 2026-11-26 on an Azure Databricks workspace with the Unity Gateway beta features
enabled. Behavior may change as the beta evolves - re-run the scripts to re-check.

## What's here

```
agent/app.py                    the external agent: ~75 lines of FastAPI, one tool (order lookup),
                                OpenAI-compatible /v1/chat/completions and /v1/responses,
                                bearer-key auth, /debug/requests shows what the gateway sent
config.example.env              copy to config.env and fill in
scripts/01..02                  host the agent on Azure App Service (free F1 tier) and test it
scripts/10..12                  Track A: agent service - register, probe invocation, workaround
scripts/20..26                  Track B: provider service, model service, rate limit, policy, logs
scripts/99_cleanup.sh           delete everything
sql/block_disputed_orders.sql   the service-policy function
```

## Prerequisites

- **Databricks**: a workspace where an account admin enabled the Unity Gateway beta features
  (account console > Previews), and the workspace preview **Unity Gateway Service Policies**
  for step 25. You need `USE CATALOG` + `CREATE SCHEMA` (or an existing schema with
  `CREATE SERVICE`, `CREATE FUNCTION`, `CREATE TABLE`), and `CREATE CONNECTION` on the
  metastore for Track A. A serverless or pro SQL warehouse (Lakehouse//RT warehouses reject
  `CREATE FUNCTION`).
- **Azure**: Contributor on a resource group. No Microsoft Foundry / Agent 365 roles needed.
- **Local**: `databricks` CLI (authenticated profile), `az` CLI (`az login`), `python3`, `curl`, `zip`.

```bash
cp config.example.env config.env   # then edit
az login
databricks auth login --profile <your-profile> --host <workspace-url>
```

## Step by step

Each script prints what it expects; the comments in each script explain why.

### 0. The external agent

```bash
./scripts/01_deploy_agent_azure.sh   # creates plan + web app, sets API key, zip-deploys agent/
./scripts/02_test_agent_direct.sh    # 401 without key; 200 for chat + responses with key
```

The agent generates a random API key into `.agent_token` (git-ignored). The same key is
later stored, encrypted, in the UC connection and the model provider service.

### Track A - agent service (registry only)

```bash
./scripts/10_trackA_register_agent_service.sh   # UC HTTP connection + agent service
./scripts/11_trackA_probe_invocation.sh         # every plausible gateway route -> no route
./scripts/12_trackA_invoke_via_connection.sh    # workaround: SQL http_request() via the connection
```

Observed:
- Registration works and the agent appears under **Unity Gateway > Agents**. Create checks
  that the referenced connection exists.
- Setting `config.rate_limits` or `config.service_policies` -> `not yet supported by UpdateAgentService`.
- Invocation probes:

  | Request | Result |
  |---|---|
  | `POST /ai-gateway/agent-services/<fqn>` (and `/chat/completions` under it) | 400 `doesn't match any known API type ... unmanaged api request` |
  | `POST /ai-gateway/agents/<fqn>/invocations`, `POST /ai-gateway/a2a/<fqn>` | 400 same |
  | `POST /ai-gateway/openai/v1/chat/completions` with `model=<agent fqn>` (with or without the provider header) | 404 `'<fqn>' does not exist` |
  | `POST /ai-gateway/mlflow/v1/chat/completions` with `model=<agent fqn>` | 404 same |
  | `POST /serving-endpoints/<fqn>/invocations` | 404 |
  | **Requests that reached the agent** | **0** |

- `http_request(conn => '<connection>', ...)` reaches the agent (HTTP 200). This path is
  governed only by `USE CONNECTION` - no gateway rate limits, policies or inference tables.

### Track B - model provider service + model service (works end to end)

```bash
./scripts/20_trackB_create_provider_service.sh   # CUSTOM provider -> https://<app>.azurewebsites.net/v1
./scripts/21_trackB_invoke_provider_service.sh   # via header Databricks-Model-Provider-Service
./scripts/22_trackB_create_model_service.sh      # model service + 2 req/min limit + inference table
./scripts/23_trackB_rate_limit.sh                # burst by name (no header) -> 429
./scripts/24_trackB_create_policy_function.sh    # creates the SQL function, prints UI steps
#   ... attach the policy in the UI (printed instructions), wait ~60 s ...
./scripts/25_trackB_test_policy.sh               # A100 allowed, A200 blocked pre_call
./scripts/26_trackB_inference_table.sh           # logged requests/responses
```

Observed:
- Chat Completions and Responses both return the agent's answer (HTTP 200). The agent's
  request log shows the gateway calling from Azure IPs with user agent `armeria/...`, body
  forwarded unchanged.
- A model not on the provider's allowlist -> 403, never forwarded.
- Calling the **model service by name** (`"model": "<catalog>.<schema>.<name>"`, no header) works.
- Rate limit 2 req/min -> HTTP 429 `REQUEST_LIMIT_EXCEEDED`. Enforcement is approximate
  (first 429 on call 3 in one run, call 4 in another).
- Service policy `DENY` -> **HTTP 200** with assistant text `This request was blocked by the
  '<policy>' service policy.`, `finish_reason: content_filter`, and a top-level
  `databricks_service_policy` object with `phase: pre_call` and your `reason`. The agent
  received only the allowed request.
- The inference table logs request, response, requester, latency, destination, and 429s.

## Gotchas (each cost a failed attempt)

1. **`base_url` is used verbatim.** Without `endpoint_route`, a custom provider POSTs to
   `base_url` itself (`.../v1`), not `.../v1/chat/completions` -> upstream 404. Set
   `endpoint_route` per target. A target has one route shared by all its API types, so expose
   one model name per API type (`acme-ops-agent` -> `chat/completions`,
   `acme-ops-agent-responses` -> `responses`).
2. `endpoint_route` is rejected on a model-service destination - set it on the provider target.
3. `external_model_config.model_provider_service` must be `model-provider-services/<fqn>`.
4. `inference_table.parent` must be `schemas/<catalog>.<schema>`.
5. Attaching a service policy is UI-only (no public API / SDK type at time of writing).
   Policy functions must transpile to CEL - stick to the documented SQL subset.
6. Lakehouse//RT SQL warehouses reject `CREATE FUNCTION`; use serverless/pro.
7. A **Databricks App** as the upstream can fail with upstream 403 `Request does not meet the
   requirements of the workspace's ingress network policy` when the workspace restricts
   ingress - the gateway's egress is not on the allowlist. A non-Databricks host avoids this.
8. Microsoft Foundry agents only accept Entra tokens (no API keys) and need a data-plane role
   (e.g. Foundry User); a custom provider sends a static bearer/header key. A thin proxy or a
   provider type that mints Entra tokens is needed for Foundry-hosted agents.

## Cleanup

```bash
./scripts/99_cleanup.sh   # deleting the model service also removed its attached policy in our runs
```

## References (public docs)

- [Register agents (agent services)](https://docs.databricks.com/aws/en/ai-gateway/agent-services)
- [Model providers external to Databricks (model provider services)](https://docs.databricks.com/aws/en/ai-gateway/model-provider-services)
- [Create and manage model provider services](https://docs.databricks.com/aws/en/ai-gateway/create-model-provider-services)
- [Query model provider services](https://docs.databricks.com/aws/en/ai-gateway/query-model-provider-services)
- [Custom model services](https://docs.databricks.com/aws/en/ai-gateway/model-services)
- [Rate limits](https://docs.databricks.com/aws/en/ai-gateway/rate-limits)
- [Service policies](https://docs.databricks.com/aws/en/data-governance/unity-catalog/service-policies/)
