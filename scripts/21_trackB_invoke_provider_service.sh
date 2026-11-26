#!/usr/bin/env bash
# Track B, step 2: invoke the agent through Unity Gateway, selecting the provider service by header.
source "$(dirname "$0")/common.sh"
H="Databricks-Model-Provider-Service: $PROVIDER_SERVICE"
before=$(agent_requests)

step "Chat Completions via Unity Gateway -> expect 200 with the agent's answer"
gw /openai/v1/chat/completions "{\"model\":\"$CHAT_MODEL\",\"messages\":[{\"role\":\"user\",\"content\":\"status of order A100?\"}]}" -H "$H"

step "Responses via Unity Gateway -> expect 200"
gw /openai/v1/responses "{\"model\":\"$RESPONSES_MODEL\",\"input\":\"order A200\"}" -H "$H"

step "Model not on the provider's allowlist -> expect 403"
gw /openai/v1/chat/completions '{"model":"gpt-4o","messages":[{"role":"user","content":"hi"}]}' -H "$H"

after=$(agent_requests)
step "Requests the agent received: $((after - before))  (expect 2; the 403 never leaves Databricks)"

step "What the gateway sent upstream (last request seen by the agent)"
curl -sS "$AGENT_URL/debug/requests" -H "Authorization: Bearer $(agent_key)" | python3 -c '
import sys, json
r = [x for x in json.load(sys.stdin)["recent"] if not x["path"].startswith("/debug")][-1]
h = r["headers"]
print("path:", r["path"]); print("user-agent:", h.get("user-agent")); print("body:", r["body"])'
