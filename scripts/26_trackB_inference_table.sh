#!/usr/bin/env bash
# Track B, step 7: every gateway call to the model service is logged (incl. 429s and policy blocks).
# Rows can take a few minutes to land.
source "$(dirname "$0")/common.sh"
step "Latest rows in ${MODEL_SERVICE}_payload"
sql "SELECT event_time, status_code, requester, latency_ms, destination_name,
            substr(request, 1, 100) AS request, substr(response, 1, 120) AS response
     FROM ${MODEL_SERVICE}_payload ORDER BY event_time DESC LIMIT 8"
