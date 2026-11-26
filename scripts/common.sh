# Shared settings and helpers. Sourced by every numbered script.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONFIG="${CONFIG:-$ROOT/config.env}"
[ -f "$CONFIG" ] || { echo "Missing $CONFIG - copy config.example.env to config.env and fill it in." >&2; exit 1; }
# shellcheck disable=SC1090
source "$CONFIG"

FQ_SCHEMA="$CATALOG.$SCHEMA"
AGENT_URL="https://${AZ_WEBAPP}.azurewebsites.net"
KEY_FILE="${KEY_FILE:-$ROOT/.agent_token}"          # agent API key, git-ignored

# UC object names
CONNECTION="${PREFIX}_conn"                          # UC HTTP connection (metastore-level name)
AGENT_SERVICE="$FQ_SCHEMA.${PREFIX}_registry"        # agent service (Track A)
PROVIDER_SERVICE="$FQ_SCHEMA.${PREFIX}_provider"     # custom model provider service (Track B)
MODEL_SERVICE="$FQ_SCHEMA.${PREFIX}"                 # model service wrapping the provider (Track B)
POLICY_FUNCTION="$FQ_SCHEMA.${PREFIX}_block_disputed_orders"
CHAT_MODEL="acme-ops-agent"                          # model names exposed by the provider service
RESPONSES_MODEL="acme-ops-agent-responses"

step() { printf '\n\033[1m== %s\033[0m\n' "$*"; }

agent_key() { cat "$KEY_FILE"; }

dbtoken() {
  databricks -p "$DATABRICKS_PROFILE" auth token -o json \
    | python3 -c 'import sys,json; print(json.load(sys.stdin)["access_token"])'
}

# dbapi <method> <path> [--json BODY]  -> Databricks REST call through the CLI
dbapi() { databricks -p "$DATABRICKS_PROFILE" api "$@"; }

# gw <path> <json-body> [extra curl args]  -> POST to Unity Gateway, prints body + HTTP code
gw() {
  local path=$1 body=$2; shift 2
  curl -sS "$DATABRICKS_HOST/ai-gateway$path" \
    -H "Authorization: Bearer $(dbtoken)" -H 'Content-Type: application/json' \
    -d "$body" "$@" -w '\nHTTP %{http_code}\n'
}

# agent_requests -> total requests the agent has received (proves whether traffic reached it)
agent_requests() {
  curl -sS "$AGENT_URL/debug/requests" -H "Authorization: Bearer $(agent_key)" \
    | python3 -c 'import sys,json; print(json.load(sys.stdin)["total_requests"])'
}

# sql "<statement>"  -> run on WAREHOUSE_ID and print the result rows
sql() {
  local body
  body=$(python3 -c 'import json,sys; print(json.dumps({"warehouse_id":sys.argv[1],"statement":sys.argv[2],"wait_timeout":"50s"}))' \
    "$WAREHOUSE_ID" "$1")
  dbapi post /api/2.0/sql/statements --json "$body" | python3 -c '
import sys, json
d = json.load(sys.stdin); s = d["status"]
print("state:", s["state"], s.get("error", {}).get("message", ""))
cols = [c["name"] for c in d.get("manifest", {}).get("schema", {}).get("columns", [])]
for row in (d.get("result", {}) or {}).get("data_array") or []:
    print(dict(zip(cols, row)))
sys.exit(0 if s["state"] == "SUCCEEDED" else 1)'
}
