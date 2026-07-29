#!/bin/bash
# Sample the Cornell gateway for intermittent retry / error behavior on one model.
#
# For each request it records the HTTP status, how many times the GATEWAY retried
# upstream, whether it fell back to another deployment, which backing deployment
# served the call, latency, and the LiteLLM call-id. Call-ids are the handle CIT
# needs to find the same request in their own Logs view, so keep them.
#
# Read-only with respect to gateway config, but it DOES issue real billed requests:
# each one costs the flat $0.0002 per-request fee ($2 per 10,000, reduced 10x
# from $0.002 on 2026-07-29) plus a handful of tokens.
# Default 15 requests is roughly $0.003.
#
# Usage:
#   bash retry-probe.sh [count] [model]
#   bash retry-probe.sh 25 claude-opus-5
#
# Env:
#   CORNELL_AI_BASE   override gateway base URL
#   SLEEP_SECS        delay between requests (default 1)

set -u

BASE="${CORNELL_AI_BASE:-https://api.ai.it.cornell.edu}"
COUNT="${1:-15}"
MODEL="${2:-claude-opus-5}"
SLEEP_SECS="${SLEEP_SECS:-1}"

KEY="${ANTHROPIC_AUTH_TOKEN:-${OPENAI_API_KEY:-}}"
if [ -z "$KEY" ]; then
  KEY=$(security find-generic-password -s cornell-ai-gateway -w 2>/dev/null || true)
fi
if [ -z "$KEY" ]; then
  echo "ERROR: no gateway key found (\$ANTHROPIC_AUTH_TOKEN, \$OPENAI_API_KEY, Keychain 'cornell-ai-gateway')" >&2
  exit 1
fi

echo "base:    $BASE"
echo "model:   $MODEL"
echo "samples: $COUNT  (est. cost \$$(awk -v n="$COUNT" 'BEGIN{printf "%.4f", n*0.0002}') in per-request fees + tokens)"
echo

# DUMP_HEADERS=1 -> print every response header from the first call, then exit.
# Useful when LiteLLM changes header names or when comparing /v1/messages
# (Anthropic passthrough) against /chat/completions, which emit different sets.
if [ "${DUMP_HEADERS:-0}" = "1" ]; then
  H=$(mktemp "${TMPDIR:-/tmp}/dh.XXXXXX")
  curl -s -D "$H" -o /dev/null "$BASE/v1/messages" \
    -H "Authorization: Bearer $KEY" \
    -H "content-type: application/json" \
    -H "anthropic-version: 2023-06-01" \
    --max-time 120 \
    -d "{\"model\":\"$MODEL\",\"max_tokens\":1,\"messages\":[{\"role\":\"user\",\"content\":\"hi\"}]}" >/dev/null 2>&1
  echo "--- response headers for $MODEL on /v1/messages ---"
  grep -iE '^(x-litellm|x-ratelimit|retry-after|anthropic)' "$H" | tr -d '\r' | sort
  rm -f "$H"
  exit 0
fi

hdr() { # header-file name -> value ("-" if absent)
  local v
  v=$(grep -i "^$2:" "$1" 2>/dev/null | head -1 | sed 's/^[^:]*:[[:space:]]*//' | tr -d '\r')
  [ -n "$v" ] && printf '%s' "$v" || printf -- '-'
}

echo "run start (UTC): $(date -u '+%Y-%m-%dT%H:%M:%SZ')"
echo "key tail:        ...${KEY: -4}"
echo
echo "Hand the UTC window + key tail + model group to the gateway admin alongside the"
echo "call-ids: a time+key filter works in any LiteLLM Logs view, whereas request-id"
echo "search is not guaranteed to be exposed."
echo

printf '%-4s %-21s %-6s %-8s %-6s %-9s %-28s %s\n' \
  "#" "UTC" "HTTP" "RETRIES" "FALLB" "MS" "MODEL-ID" "CALL-ID"

fails=0; retried=0; ok=0
declare -a BADIDS=()
LOG=$(mktemp "${TMPDIR:-/tmp}/retryprobe.XXXXXX")

i=1
while [ "$i" -le "$COUNT" ]; do
  H=$(mktemp "${TMPDIR:-/tmp}/rh.XXXXXX")
  B=$(mktemp "${TMPDIR:-/tmp}/rb.XXXXXX")
  ts=$(date -u '+%Y-%m-%dT%H:%M:%SZ')

  # NOTE: /v1/messages (Anthropic passthrough) does NOT emit
  # x-litellm-response-duration-ms -- that header only appears on
  # /chat/completions. Measure wall-clock client-side instead.
  read -r code secs <<<"$(curl -s -D "$H" -o "$B" -w '%{http_code} %{time_total}' \
    "$BASE/v1/messages" \
    -H "Authorization: Bearer $KEY" \
    -H "content-type: application/json" \
    -H "anthropic-version: 2023-06-01" \
    --max-time 120 \
    -d "{\"model\":\"$MODEL\",\"max_tokens\":1,\"messages\":[{\"role\":\"user\",\"content\":\"hi\"}]}" \
    2>/dev/null || echo "ERR 0")"

  ms=$(awk -v s="$secs" 'BEGIN{printf "%d", s*1000}')
  r=$(hdr "$H" x-litellm-attempted-retries)
  f=$(hdr "$H" x-litellm-attempted-fallbacks)
  mid=$(hdr "$H" x-litellm-model-id)
  cid=$(hdr "$H" x-litellm-call-id)

  printf '%-4s %-21s %-6s %-8s %-6s %-9s %-28s %s\n' \
    "$i" "$ts" "$code" "$r" "$f" "${ms%%.*}" "${mid:0:28}" "$cid"
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
    "$i" "$ts" "$code" "$r" "$f" "$ms" "$mid" "$cid" >> "$LOG"

  if [ "$code" != "200" ]; then
    fails=$((fails+1))
    BADIDS+=("$cid")
    printf '     error body: %s\n' "$(head -c 300 "$B" | tr -d '\n')"
  else
    ok=$((ok+1))
  fi
  case "$r" in ''|-|0) ;; *) retried=$((retried+1)) ;; esac

  rm -f "$H" "$B"
  i=$((i+1))
  [ "$i" -le "$COUNT" ] && sleep "$SLEEP_SECS"
done

echo
echo "=== summary ==="
echo "ok:               $ok / $COUNT"
echo "non-200:          $fails"
echo "gateway retried:  $retried"
echo
echo "requests per backing deployment (model-id):"
awk -F'\t' '{print $7}' "$LOG" | sort | uniq -c | sort -rn | sed 's/^/  /'
echo
echo "non-200 count per backing deployment:"
awk -F'\t' '$3!=200 {print $7}' "$LOG" | sort | uniq -c | sort -rn | sed 's/^/  /'
[ "$fails" -eq 0 ] && echo "  (none)"
echo
echo "run end (UTC):   $(date -u '+%Y-%m-%dT%H:%M:%SZ')"
if [ "$fails" -gt 0 ]; then
  echo
  echo "UTC window of the failures (give this to the gateway admin):"
  awk -F'\t' '$3!=200 {print $2}' "$LOG" | sort | sed -n '1p;$p' | paste -sd' -> ' - | sed 's/^/  /'
  echo
  echo "failing call-ids:"
  awk -F'\t' '$3!=200 {printf "  %s  %s\n", $2, $8}' "$LOG"
fi
echo
echo "raw TSV: $LOG"
