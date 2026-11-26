#!/usr/bin/env bash
# Step 2: call the agent directly (no Databricks) to prove it works and is protected.
source "$(dirname "$0")/common.sh"

step "No API key -> expect 401"
curl -sS -X POST "$AGENT_URL/v1/chat/completions" -H 'Content-Type: application/json' \
  -d '{"model":"x","messages":[{"role":"user","content":"order A100"}]}' -w '\nHTTP %{http_code}\n'

step "Chat Completions with API key -> expect 200"
curl -sS -X POST "$AGENT_URL/v1/chat/completions" -H "Authorization: Bearer $(agent_key)" \
  -H 'Content-Type: application/json' \
  -d '{"model":"acme-ops-agent","messages":[{"role":"user","content":"status of order A200?"}]}' -w '\nHTTP %{http_code}\n'

step "Responses with API key -> expect 200"
curl -sS -X POST "$AGENT_URL/v1/responses" -H "Authorization: Bearer $(agent_key)" \
  -H 'Content-Type: application/json' \
  -d '{"model":"acme-ops-agent","input":"order A100"}' -w '\nHTTP %{http_code}\n'
