#!/usr/bin/env bash
# Track B, step 5: create the service-policy function, then attach it in the UI.
# (Attaching a service policy is UI-only at the time of writing; there is no public API/SDK type.)
source "$(dirname "$0")/common.sh"

step "Create $POLICY_FUNCTION (deny any request that mentions order A200)"
sql "$(sed "s/__POLICY_FUNCTION__/$POLICY_FUNCTION/" "$ROOT/sql/block_disputed_orders.sql")"

MS_PATH=$(echo "$MODEL_SERVICE" | tr . /)
cat <<EOF

Now attach it in the UI (requires the workspace preview "Unity Gateway Service Policies"):
  1. Open $DATABRICKS_HOST/explore/model-services/$MS_PATH  -> tab "Policies (Beta)" -> New policy
  2. Choose "Service policy". Name: ${PREFIX}_block_disputed_orders
  3. Guardrail type: Custom.  Implementation: Custom function.  Select existing -> $POLICY_FUNCTION
  4. Create policy. Wait ~30-60 s for it to propagate, then run 25_trackB_test_policy.sh
EOF
