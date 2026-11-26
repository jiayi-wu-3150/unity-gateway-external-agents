#!/usr/bin/env bash
# Track A, step 1: register the Azure agent as a UC agent service (Beta).
# Needs CREATE CONNECTION on the metastore, CREATE SERVICE on the schema.
source "$(dirname "$0")/common.sh"

step "Schema $FQ_SCHEMA (created if missing)"
databricks -p "$DATABRICKS_PROFILE" schemas create "$SCHEMA" "$CATALOG" \
  --comment "Unity Gateway external agent tests" -o json >/dev/null 2>&1 || echo "(schema already exists)"

step "UC HTTP connection $CONNECTION -> $AGENT_URL/v1 (bearer = agent API key)"
BODY=$(python3 -c '
import json, sys
print(json.dumps({"name": sys.argv[1], "connection_type": "HTTP",
  "comment": "HTTP connection to the Azure-hosted external agent",
  "options": {"host": sys.argv[2], "port": "443", "base_path": "/v1", "bearer_token": sys.argv[3]}}))' \
  "$CONNECTION" "$AGENT_URL" "$(agent_key)")
dbapi post /api/2.1/unity-catalog/connections --json "$BODY" \
  | python3 -c 'import sys,json; d=json.load(sys.stdin); print(d["full_name"], d["securable_kind"], d["url"])'

step "Agent service $AGENT_SERVICE"
dbapi post "/api/2.1/unity-catalog/agent-services?parent=schemas/$FQ_SCHEMA&agent_service_id=${PREFIX}_registry" --json "{
  \"agent_service_type\": \"AGENT_SERVICE_TYPE_EXTERNAL\",
  \"comment\": \"acme-ops-agent (order status) hosted on Azure App Service $AZ_WEBAPP\",
  \"config\": {
    \"source_connection\": {\"name\": \"connections/$CONNECTION\"},
    \"base_path\": \"/chat/completions\",
    \"system_prompt\": \"You are acme-ops-agent.\"
  }
}"

step "Agent service create validates the connection -> expect 'does not exist'"
dbapi post "/api/2.1/unity-catalog/agent-services?parent=schemas/$FQ_SCHEMA&agent_service_id=${PREFIX}_bad_conn" --json '{
  "agent_service_type": "AGENT_SERVICE_TYPE_EXTERNAL",
  "config": {"source_connection": {"name": "connections/this_connection_does_not_exist"}}
}' 2>&1 || true

step "Rate limits and service policies on an agent service -> expect 'not yet supported'"
for f in rate_limits service_policies; do
  dbapi patch "/api/2.1/unity-catalog/agent-services/$AGENT_SERVICE?update_mask=config.$f" \
    --json "{\"config\":{\"$f\":[]}}" 2>&1 || true
done
