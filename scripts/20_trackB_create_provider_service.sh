#!/usr/bin/env bash
# Track B, step 1: register the Azure agent as a CUSTOM model provider service.
#
# Gotcha: without endpoint_route the gateway POSTs to base_url unchanged (here: /v1),
# it does NOT append /chat/completions. Each target has ONE route shared by its API types,
# so expose one model name per API type.
source "$(dirname "$0")/common.sh"

databricks -p "$DATABRICKS_PROFILE" schemas create "$SCHEMA" "$CATALOG" -o json >/dev/null 2>&1 || true

step "Model provider service $PROVIDER_SERVICE -> $AGENT_URL/v1"
BODY=$(python3 -c '
import json, sys
url, key, chat, resp = sys.argv[1:5]
print(json.dumps({
  "comment": "External agent acme-ops-agent hosted on Azure App Service, registered as a CUSTOM model provider",
  "config": {
    "provider_type": "EXTERNAL_MODEL_PROVIDER_TYPE_CUSTOM",
    "targets": [
      {"model": chat, "native_api_types": ["openai/v1/chat/completions"], "endpoint_route": "chat/completions"},
      {"model": resp, "native_api_types": ["openai/v1/responses"],        "endpoint_route": "responses"}],
    "custom": {"direct": {"base_url": url + "/v1", "api_key": {"plaintext": key}}}}}))' \
  "$AGENT_URL" "$(agent_key)" "$CHAT_MODEL" "$RESPONSES_MODEL")
dbapi post "/api/2.1/unity-catalog/model-provider-services?parent=schemas/$FQ_SCHEMA&model_provider_service_id=${PREFIX}_provider" \
  --json "$BODY" | python3 -c '
import sys, json
d = json.load(sys.stdin)
print(d["name"], d["config"]["custom"]["direct"]["base_url"])
for t in d["config"]["targets"]: print("  target:", t["model"], t["native_api_types"], t.get("endpoint_route"))'
