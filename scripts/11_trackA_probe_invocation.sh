#!/usr/bin/env bash
# Track A, step 2: try every plausible way to invoke the agent service through Unity Gateway.
# Expected (beta): none route to the agent. The agent's own request log proves nothing arrived.
source "$(dirname "$0")/common.sh"

BODY="{\"model\":\"$AGENT_SERVICE\",\"messages\":[{\"role\":\"user\",\"content\":\"order A100\"}]}"
before=$(agent_requests)

probe() {
  local label=$1; shift
  printf '%-62s ' "$label"
  curl -sS -o /tmp/ug_probe.out -w '%{http_code}  ' "$@" -H "Authorization: Bearer $(dbtoken)" \
    -H 'Content-Type: application/json' -d "$BODY"
  head -c 140 /tmp/ug_probe.out | tr '\n' ' '; echo
}

step "Invocation probes against $AGENT_SERVICE"
probe "POST /ai-gateway/agent-services/<fqn>"                  "$DATABRICKS_HOST/ai-gateway/agent-services/$AGENT_SERVICE"
probe "POST /ai-gateway/agent-services/<fqn>/chat/completions" "$DATABRICKS_HOST/ai-gateway/agent-services/$AGENT_SERVICE/chat/completions"
probe "POST /ai-gateway/agents/<fqn>/invocations"              "$DATABRICKS_HOST/ai-gateway/agents/$AGENT_SERVICE/invocations"
probe "POST /ai-gateway/a2a/<fqn>"                             "$DATABRICKS_HOST/ai-gateway/a2a/$AGENT_SERVICE"
probe "POST /ai-gateway/openai/v1/chat/completions model=<fqn>" "$DATABRICKS_HOST/ai-gateway/openai/v1/chat/completions"
probe "  ... + Databricks-Model-Provider-Service: <fqn>"       "$DATABRICKS_HOST/ai-gateway/openai/v1/chat/completions" -H "Databricks-Model-Provider-Service: $AGENT_SERVICE"
probe "POST /ai-gateway/mlflow/v1/chat/completions model=<fqn>" "$DATABRICKS_HOST/ai-gateway/mlflow/v1/chat/completions"
probe "POST /serving-endpoints/<fqn>/invocations"              "$DATABRICKS_HOST/serving-endpoints/$AGENT_SERVICE/invocations"

after=$(agent_requests)
step "Requests the agent received during the probes: $((after - before))"
