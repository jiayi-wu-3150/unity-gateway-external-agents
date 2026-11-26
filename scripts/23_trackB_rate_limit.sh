#!/usr/bin/env bash
# Track B, step 4: call the model service by name (no header) in a burst; expect HTTP 429 once
# the 2 requests/minute service limit is hit. Observed: enforcement is approximate - one run returned
# the first 429 on call 3, another on call 4. A new model service can take a few seconds to route.
source "$(dirname "$0")/common.sh"
sleep "${WARMUP_SECONDS:-10}"
TOK=$(dbtoken)
for i in 1 2 3 4 5; do
  printf 'request %s: ' "$i"
  curl -sS "$DATABRICKS_HOST/ai-gateway/openai/v1/chat/completions" -H "Authorization: Bearer $TOK" \
    -H 'Content-Type: application/json' -w '  HTTP %{http_code}\n' -o /tmp/ug_rl.out \
    -d "{\"model\":\"$MODEL_SERVICE\",\"messages\":[{\"role\":\"user\",\"content\":\"order A30$i\"}]}"
  python3 -c '
import json
d = json.load(open("/tmp/ug_rl.out"))
print("   ", d["choices"][0]["message"]["content"] if "choices" in d else (d.get("error_code"), d.get("message", "")[:90]))'
done
