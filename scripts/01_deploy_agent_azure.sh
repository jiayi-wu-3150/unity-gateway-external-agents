#!/usr/bin/env bash
# Step 1: host the external agent on Azure App Service (Linux, Python 3.11).
# Idempotent: reuses the plan / web app if they already exist.
source "$(dirname "$0")/common.sh"

az account set --subscription "$AZ_SUBSCRIPTION"

if [ ! -s "$KEY_FILE" ]; then
  step "Generate a random API key for the agent -> $KEY_FILE"
  python3 -c 'import secrets; print("ugt_" + secrets.token_urlsafe(24))' > "$KEY_FILE"
  chmod 600 "$KEY_FILE"
fi

TAGS=(owner="$OWNER_TAG" purpose=unity-gateway-external-agent-test)

step "App Service plan $AZ_PLAN ($AZ_SKU)"
if ! az appservice plan show -g "$AZ_RESOURCE_GROUP" -n "$AZ_PLAN" -o none 2>/dev/null; then
  az appservice plan create -g "$AZ_RESOURCE_GROUP" -n "$AZ_PLAN" --is-linux --sku "$AZ_SKU" \
    -l "$AZ_LOCATION" --tags "${TAGS[@]}" -o none
fi

step "Web app $AZ_WEBAPP"
if ! az webapp show -g "$AZ_RESOURCE_GROUP" -n "$AZ_WEBAPP" -o none 2>/dev/null; then
  az webapp create -g "$AZ_RESOURCE_GROUP" -p "$AZ_PLAN" -n "$AZ_WEBAPP" --runtime "PYTHON:3.11" \
    --tags "${TAGS[@]}" -o none
fi

step "Configure startup command, API key, HTTPS only"
az webapp config set -g "$AZ_RESOURCE_GROUP" -n "$AZ_WEBAPP" -o none \
  --startup-file "gunicorn -w 1 -k uvicorn.workers.UvicornWorker --bind 0.0.0.0:8000 app:app"
az webapp config appsettings set -g "$AZ_RESOURCE_GROUP" -n "$AZ_WEBAPP" -o none \
  --settings AGENT_TOKEN="$(agent_key)" SCM_DO_BUILD_DURING_DEPLOYMENT=true
az webapp update -g "$AZ_RESOURCE_GROUP" -n "$AZ_WEBAPP" --https-only true -o none

step "Zip-deploy agent/ (Oryx installs requirements.txt)"
ZIP="$(mktemp -d)/agent.zip"
(cd "$ROOT/agent" && zip -q "$ZIP" app.py requirements.txt)
az webapp deploy -g "$AZ_RESOURCE_GROUP" -n "$AZ_WEBAPP" --src-path "$ZIP" --type zip -o none

step "Wait for $AGENT_URL/health"
for _ in $(seq 1 60); do
  code=$(curl -s -o /dev/null -w '%{http_code}' --max-time 20 "$AGENT_URL/health" || true)
  [ "$code" = 200 ] && break
  sleep 10
done
curl -sS "$AGENT_URL/health"; echo
echo "Agent URL: $AGENT_URL"
