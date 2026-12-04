#!/usr/bin/env bash
# =============================================================================
# koyeb-redeploy.sh - Triggers a Koyeb service redeploy and publishes the id of
# the deployment it created.
#
# Usage: run: bash .github/scripts/deploy/koyeb-redeploy.sh
#   Requires KOYEB_API_KEY and KOYEB_SERVICE_ID (Actions secrets).
#   KOYEB_API_BASE overrides the API root (default https://app.koyeb.com), so the
#   call can be exercised against a local stub.
#
# Produces: deployment_id in $GITHUB_OUTPUT, read by koyeb-wait-healthy.sh as
# KOYEB_DEPLOYMENT_ID. The log shows the HTTP status and the deployment id only.
#
# The reply body is never printed. It is the new Deployment, and its
# definition.env carries every environment value of the service; GitHub masks
# only the secrets a job references, so printing it published the database
# credentials and the JWT secret in a public log. On an error the script prints
# the API's code and message fields, which hold no configuration.
#
# FAILURE MODE:
#   PASSES when Koyeb answers 200/201/202 with a .deployment.id.
#   FAILS when the request gets no answer within the bounds below, on any other
#     status, or when the reply carries no deployment id (polling the service
#     instead would report the old instance as healthy - ADR 042).
#   NEVER RETRIES: a POST that may already have been accepted would queue a
#     second deployment.
# =============================================================================

set -euo pipefail

API_BASE="${KOYEB_API_BASE:-https://app.koyeb.com}"

# A status call answers in under a second; 30s covers Koyeb accepting and
# queueing a deployment while still bounding a black-holed connection.
CONNECT_TIMEOUT=10
MAX_TIME=30

RESPONSE_FILE=$(mktemp)
trap 'rm -f "$RESPONSE_FILE"' EXIT

echo "Triggering Koyeb redeploy."

set +e
HTTP_CODE=$(curl -sS -o "$RESPONSE_FILE" -w "%{http_code}" \
  --connect-timeout "$CONNECT_TIMEOUT" \
  --max-time "$MAX_TIME" \
  -X POST "$API_BASE/v1/services/$KOYEB_SERVICE_ID/redeploy" \
  -H "Authorization: Bearer $KOYEB_API_KEY" \
  -H "Content-Type: application/json" \
  -d '{}')
CURL_EXIT=$?
set -e

if [ "$CURL_EXIT" -ne 0 ]; then
  echo "::error::Redeploy request got no response (curl exit $CURL_EXIT, limits ${CONNECT_TIMEOUT}s/${MAX_TIME}s)."
  exit 1
fi

echo "HTTP status: $HTTP_CODE"

case "$HTTP_CODE" in
  200|201|202) ;;
  *)
    REASON=$(jq -r '"\(.code // "no code"): \(.message // "no message")"' "$RESPONSE_FILE" 2>/dev/null \
      || printf 'unreadable error body')
    echo "::error::Koyeb refused the redeploy (HTTP $HTTP_CODE) - $REASON"
    exit 1
    ;;
esac

DEPLOYMENT_ID=$(jq -r '.deployment?.id // empty' "$RESPONSE_FILE" 2>/dev/null || printf '')

if [ -z "$DEPLOYMENT_ID" ]; then
  echo "::error::Koyeb accepted the redeploy (HTTP $HTTP_CODE) but the reply carries no .deployment.id; there is no deployment to watch."
  exit 1
fi

echo "Deployment id: $DEPLOYMENT_ID"

if [ -n "${GITHUB_OUTPUT:-}" ]; then
  echo "deployment_id=$DEPLOYMENT_ID" >> "$GITHUB_OUTPUT"
else
  # Only reachable outside Actions, when the script runs against a local stub.
  echo "NOTE: GITHUB_OUTPUT is unset; deployment_id not published." >&2
fi
