#!/usr/bin/env bash
# Delete everything this repo created. Asks before deleting the Azure resources.
# Deleting the model service also removes its attached service policy (observed), so no UI step is needed.
source "$(dirname "$0")/common.sh"
set +e

step "Unity Catalog objects"
dbapi delete "/api/2.1/unity-catalog/model-services/$MODEL_SERVICE"              && echo "deleted $MODEL_SERVICE"
dbapi delete "/api/2.1/unity-catalog/model-provider-services/$PROVIDER_SERVICE"  && echo "deleted $PROVIDER_SERVICE"
dbapi delete "/api/2.1/unity-catalog/agent-services/$AGENT_SERVICE"              && echo "deleted $AGENT_SERVICE"
dbapi delete "/api/2.1/unity-catalog/connections/$CONNECTION"                    && echo "deleted connection $CONNECTION"
sql "DROP FUNCTION IF EXISTS $POLICY_FUNCTION"
sql "DROP TABLE IF EXISTS ${MODEL_SERVICE}_payload"

step "Azure web app $AZ_WEBAPP (Azure also deletes plan $AZ_PLAN if this was its last app)"
read -r -p "Delete Azure web app $AZ_WEBAPP? [y/N] " ans
if [ "$ans" = y ]; then
  az webapp delete -g "$AZ_RESOURCE_GROUP" -n "$AZ_WEBAPP" && echo "deleted web app $AZ_WEBAPP"
fi
