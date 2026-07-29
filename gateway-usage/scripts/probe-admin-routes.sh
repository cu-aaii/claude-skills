#!/bin/bash
# Probe which LiteLLM management routes the local Cornell gateway key can reach.
# Read-only: every probe is a GET. The key is resolved internally and never printed
# beyond its last 4 characters.
#
# Usage: bash probe-admin-routes.sh
# Output: one line per route -> METHOD  PATH  HTTP_STATUS
#   200 = allowed, 401 = bad key, 403 = route not permitted for this key,
#   404 = route absent on this deployment.

set -u

BASE="${CORNELL_AI_BASE:-https://api.ai.it.cornell.edu}"

KEY="${ANTHROPIC_AUTH_TOKEN:-${OPENAI_API_KEY:-}}"
if [ -z "$KEY" ]; then
  KEY=$(security find-generic-password -s cornell-ai-gateway -w 2>/dev/null || true)
fi
if [ -z "$KEY" ]; then
  echo "ERROR: no gateway key found (checked \$ANTHROPIC_AUTH_TOKEN, \$OPENAI_API_KEY, Keychain 'cornell-ai-gateway')" >&2
  exit 1
fi

echo "base:     $BASE"
echo "key tail: ...${KEY: -4}"
echo

# Set SHOW_BODY=1 to also print each response body (truncated). Bodies from this
# gateway echo the key's *hashed* token in the error text, never the plaintext key.
SHOW_BODY="${SHOW_BODY:-0}"

probe() {
  local method="$1" path="$2" code body tmp
  tmp=$(mktemp "${TMPDIR:-/tmp}/probe.XXXXXX")
  code=$(curl -s -o "$tmp" -w '%{http_code}' -X "$method" "$BASE$path" \
    -H "Authorization: Bearer $KEY" --max-time 20 2>/dev/null || echo "ERR")
  printf '%-5s %-30s %s\n' "$method" "$path" "$code"
  if [ "$SHOW_BODY" = "1" ]; then
    body=$(head -c 400 "$tmp" | tr -d '\n')
    [ -n "$body" ] && printf '      body: %s\n' "$body"
  fi
  rm -f "$tmp"
}

for path in \
  /health/readiness \
  /v1/models \
  /model/info \
  /model_group/info \
  /key/info \
  /key/list \
  /user/info \
  /team/info \
  /team/list \
  /budget/list \
  /customer/list \
  /organization/list \
  /spend/logs \
  /spend/tags \
  /global/spend/report \
  /global/spend/keys
do
  probe GET "$path"
done
