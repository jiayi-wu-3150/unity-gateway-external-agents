#!/usr/bin/env bash
# Track A, step 3: the workaround - invoke the agent through its backing UC connection
# (governed by USE CONNECTION; no Unity Gateway rate limits / policies / inference tables apply).
source "$(dirname "$0")/common.sh"

step "SQL http_request() through connection $CONNECTION"
sql "SELECT r.status_code, r.text FROM (
  SELECT http_request(
    conn    => '$CONNECTION',
    method  => 'POST',
    path    => '/chat/completions',
    headers => map('Content-Type', 'application/json'),
    json    => to_json(named_struct(
                 'model', 'acme-ops-agent',
                 'messages', array(named_struct('role', 'user', 'content', 'what is the status of order A300?'))))
  ) AS r)"
