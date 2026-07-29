#!/bin/bash
# Minimal standalone reproduction for intermittent claude-opus-5 503s on the
# Cornell AI Gateway. Self-contained: no repo, no jq, no python needed.
#
# Reads the caller's OWN gateway key from $ANTHROPIC_AUTH_TOKEN (or $OPENAI_API_KEY).
# Never prints the key. Safe to share.
#
# Usage:  export ANTHROPIC_AUTH_TOKEN=sk-...   &&  bash repro-opus5-503.sh
# Vary:   MODEL=claude-opus-4-7 N=10 bash repro-opus5-503.sh   (clean control)

N="${N:-20}"
MODEL="${MODEL:-claude-opus-5}"
KEY="${ANTHROPIC_AUTH_TOKEN:-${OPENAI_API_KEY:-}}"
[ -z "$KEY" ] && { echo "Set ANTHROPIC_AUTH_TOKEN to your gateway key first."; exit 1; }

echo "model=$MODEL  samples=$N  start=$(date -u '+%Y-%m-%dT%H:%M:%SZ')"
fail=0
for i in $(seq 1 "$N"); do
  H=$(mktemp); B=$(mktemp); T=$(date -u '+%H:%M:%SZ')
  C=$(curl -s -D "$H" -o "$B" -w '%{http_code}' \
    https://api.ai.it.cornell.edu/v1/messages \
    -H "Authorization: Bearer $KEY" \
    -H 'content-type: application/json' \
    -H 'anthropic-version: 2023-06-01' \
    -d "{\"model\":\"$MODEL\",\"max_tokens\":1,\"messages\":[{\"role\":\"user\",\"content\":\"hi\"}]}")
  R=$(grep -i '^x-litellm-attempted-retries:' "$H" | tr -d '\r' | awk '{print $2}')
  ID=$(grep -i '^x-litellm-call-id:' "$H" | tr -d '\r' | awk '{print $2}')
  echo "$i $T http=$C retries=${R:--} call-id=$ID"
  if [ "$C" != "200" ]; then
    fail=$((fail+1)); echo "   $(head -c 220 "$B" | tr -d '\n')"
  fi
  rm -f "$H" "$B"; sleep 1
done
echo "failed $fail of $N   end=$(date -u '+%Y-%m-%dT%H:%M:%SZ')"
