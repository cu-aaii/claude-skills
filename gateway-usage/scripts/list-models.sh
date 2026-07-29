#!/bin/bash
# List model names the Cornell gateway exposes to this key. Read-only.
# The key is resolved internally and never printed.
#
# Usage: bash list-models.sh [filter-substring]

set -u

BASE="${CORNELL_AI_BASE:-https://api.ai.it.cornell.edu}"
FILTER="${1:-}"

KEY="${ANTHROPIC_AUTH_TOKEN:-${OPENAI_API_KEY:-}}"
if [ -z "$KEY" ]; then
  KEY=$(security find-generic-password -s cornell-ai-gateway -w 2>/dev/null || true)
fi
if [ -z "$KEY" ]; then
  echo "ERROR: no gateway key found" >&2
  exit 1
fi

out=$(mktemp "${TMPDIR:-/tmp}/models.XXXXXX")
code=$(curl -s -o "$out" -w '%{http_code}' "$BASE/v1/models" \
  -H "Authorization: Bearer $KEY" --max-time 30)

if [ "$code" != "200" ]; then
  echo "ERROR: /v1/models returned HTTP $code" >&2
  head -c 300 "$out" >&2; echo >&2
  rm -f "$out"; exit 2
fi

if command -v jq >/dev/null 2>&1; then
  jq -r '.data[].id' "$out" | sort
else
  tr ',' '\n' < "$out" | sed -n 's/.*"id":"\([^"]*\)".*/\1/p' | sort
fi | { [ -n "$FILTER" ] && grep -i -- "$FILTER" || cat; }

rm -f "$out"
