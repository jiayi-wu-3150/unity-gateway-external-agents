#!/usr/bin/env bash
# Track B, step 3: wrap the provider in a model service so callers use a plain name (no header),
# with a service rate limit (2 requests/minute) and an inference table.
#
# Gotchas found while building this:
#   - external_model_config.model_provider_service must be "model-provider-services/<fqn>"
#   - endpoint_route is NOT allowed on a model-service destination (set it on the provider target)
#   - inference_table.parent must be "schemas/<catalog>.<schema>"
source "$(dirname "$0")/common.sh"

step "Model service $MODEL_SERVICE"
dbapi post "/api/2.1/unity-catalog/model-services?parent=schemas/$FQ_SCHEMA&model_service_id=$PREFIX" --json "{
  \"comment\": \"Governed model service wrapping the Azure-hosted external agent. Rate limit 2 requests/minute.\",
  \"config\": {
    \"routing\": {\"destinations\": [{
      \"name\": \"azure-agent\",
      \"destination_type\": \"DESTINATION_TYPE_EXTERNAL_FOUNDATION_MODEL\",
      \"external_model_config\": {
        \"model_provider_service\": \"model-provider-services/$PROVIDER_SERVICE\",
        \"target\": {\"model\": \"$CHAT_MODEL\", \"native_api_types\": [\"openai/v1/chat/completions\"]}},
      \"traffic_percentage\": 100}]},
    \"rate_limits\": [{\"key\": \"RATE_LIMIT_KEY_SERVICE\", \"renewal_period\": \"RATE_LIMIT_RENEWAL_PERIOD_MINUTE\", \"requests\": 2}],
    \"inference_table\": {\"parent\": \"schemas/$FQ_SCHEMA\", \"table_name_prefix\": \"$PREFIX\"}
  }
}" | python3 -c '
import sys, json
d = json.load(sys.stdin); c = d["config"]
print(d["name"], "supported_api_types:", d.get("supported_api_types"))
print("  rate_limits:", c["rate_limits"]); print("  inference table:", c["inference_table"]["table"])'
