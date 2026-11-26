#!/usr/bin/env bash
# Track B, step 6: one allowed and one denied request through the model service.
# A DENY on a chat API returns HTTP 200 with a block message + a top-level databricks_service_policy
# object, and the request never reaches the agent. Calls are spaced to stay under the 2 QPM limit.
source "$(dirname "$0")/common.sh"
before=$(agent_requests)

step "Allowed: order A100 -> agent answers"
gw /openai/v1/chat/completions "{\"model\":\"$MODEL_SERVICE\",\"messages\":[{\"role\":\"user\",\"content\":\"what is the status of order A100?\"}]}"
sleep 31
step "Denied by policy: order A200 -> block message, finish_reason content_filter"
gw /openai/v1/chat/completions "{\"model\":\"$MODEL_SERVICE\",\"messages\":[{\"role\":\"user\",\"content\":\"what is the status of order A200?\"}]}"

after=$(agent_requests)
step "Requests the agent received: $((after - before))  (expect 1 - the denied call was stopped pre_call)"
