#!/usr/bin/env bash
# gateway-usage/usage.sh
#
# Checks a Cornell AI Gateway (LiteLLM) virtual key's real-time spend and
# remaining budget. Two data sources, in order of reliability on the Cornell
# gateway (verified against production 2026-07-22, LiteLLM 1.93.0):
#
#   1. Response headers on a live completion call (x-litellm-key-spend,
#      x-litellm-key-max-budget, x-litellm-response-cost, ...). This is the
#      ONLY source available to a normal end-user key on the Cornell
#      gateway -- see note below.
#   2. GET /key/info, GET /user/info, /spend/logs. These endpoints exist in
#      LiteLLM but on the Cornell deployment a normal virtual key gets:
#        403 "Virtual key is not allowed to call this route. Only allowed
#        to call routes: ['llm_api_routes']."
#      The script still attempts /key/info (some keys/teams may be granted
#      broader access) and reports whichever result it gets, but end users
#      should expect the 403 and rely on the header-based numbers instead.
#
# Dependencies: curl, awk, sed, mktemp (all present on macOS, Linux, and the
# Cowork sandbox). jq is used only for the --json flag and is optional; if it
# is absent the script builds JSON with printf instead.
#
# Never prints the full key. Exit codes: 0 = ok, 1 = no key found,
# 2 = gateway call failed / non-200, 3 = usage/help.

set -u

GATEWAY_BASE="${GATEWAY_BASE:-https://api.ai.it.cornell.edu}"
CHECK_MODEL="${GATEWAY_USAGE_MODEL:-anthropic.claude-4.5-haiku}"

usage() {
  cat <<'EOF'
Usage: usage.sh [--json] [--debug]

  --json    Print machine-readable JSON instead of the human summary.
  --debug   Also print the raw response headers from the probe call.

Checks Cornell AI Gateway (LiteLLM) spend/budget for the resolved key.
The gateway key is resolved in this order (first hit wins), matching the
gemini-search skill so one file works across every environment:
  1. $ANTHROPIC_AUTH_TOKEN (or $OPENAI_API_KEY as a fallback)   [Claude Code CLI]
  2. macOS Keychain: service "cornell-ai-gateway", account "$(id -un)"  [managed Mac]
  3. Config file "gateway_key" field: $CORNELL_AI_HELPER_CONFIG,
     $XDG_CONFIG_HOME/cornell-ai-helper/config.toml (default
     ~/.config/cornell-ai-helper/config.toml), /etc/cornell-ai-helper/config.toml
  4. Cowork sandbox mount:
     $HOME/mnt/.local-plugins/marketplaces/org-provisioned/cornell-extras/config.toml
EOF
}

JSON_OUT=0
DEBUG=0
for arg in "${@:-}"; do
  case "$arg" in
    --json) JSON_OUT=1 ;;
    --debug) DEBUG=1 ;;
    -h|--help) usage; exit 3 ;;
  esac
done

# --- Step 1: resolve the token. Never echo it. -----------------------------
# Same 4-source order as the gemini-search skill. Each probe no-ops silently
# when its source is absent, so this block is safe to run in any environment.
# macOS mktemp ignores $TMPDIR unless told to with -p; some sandboxed
# environments (e.g. Claude Code's own sandbox) only allow writes under
# $TMPDIR, not mktemp's hardcoded default. Force -p when TMPDIR is set.
MKTEMP_ARGS=()
[ -n "${TMPDIR:-}" ] && MKTEMP_ARGS=(-p "$TMPDIR")
mktemp() { command mktemp "${MKTEMP_ARGS[@]}" "$@"; }

TOKEN="${ANTHROPIC_AUTH_TOKEN:-${OPENAI_API_KEY:-}}"

if [ -z "$TOKEN" ] && command -v security >/dev/null 2>&1; then
  TOKEN="$(security find-generic-password -s cornell-ai-gateway -a "$(id -un)" -w 2>/dev/null || true)"
fi

if [ -z "$TOKEN" ]; then
  for cfg in "${CORNELL_AI_HELPER_CONFIG:-}" \
             "${XDG_CONFIG_HOME:-$HOME/.config}/cornell-ai-helper/config.toml" \
             "/etc/cornell-ai-helper/config.toml" \
             "$HOME/mnt/.local-plugins/marketplaces/org-provisioned/cornell-extras/config.toml"; do
    [ -n "$cfg" ] && [ -f "$cfg" ] || continue
    TOKEN="$(sed -n 's/^[[:space:]]*gateway_key[[:space:]]*=[[:space:]]*"\{0,1\}\([^"]*\)"\{0,1\}.*$/\1/p' "$cfg" | head -1)"
    [ -n "$TOKEN" ] && break
  done
fi

if [ -z "$TOKEN" ]; then
  echo "ERROR: No Cornell AI Gateway token found." >&2
  echo "Checked: \$ANTHROPIC_AUTH_TOKEN / \$OPENAI_API_KEY, macOS Keychain (service cornell-ai-gateway)," >&2
  echo "config.toml (gateway_key), and the Cowork plugin mount." >&2
  echo "Set one of these, e.g.: export ANTHROPIC_AUTH_TOKEN=sk-..." >&2
  exit 1
fi

KEY_TAIL="${TOKEN: -4}"

# --- Step 2: cheap 1-token completion to capture live x-litellm-* headers --
HDR_FILE="$(mktemp)"
BODY_FILE="$(mktemp)"
KEYINFO_FILE=""
KEYINFO_HDR_FILE=""
trap 'rm -f "$HDR_FILE" "$BODY_FILE" "${KEYINFO_FILE:-}" "${KEYINFO_HDR_FILE:-}" 2>/dev/null || true' EXIT

HTTP_STATUS=$(curl -sS -D "$HDR_FILE" -o "$BODY_FILE" -w '%{http_code}' --max-time 30 \
  -X POST "$GATEWAY_BASE/v1/chat/completions" \
  -H "Authorization: Bearer $TOKEN" \
  -H "Content-Type: application/json" \
  -d "{\"model\":\"$CHECK_MODEL\",\"messages\":[{\"role\":\"user\",\"content\":\"hi\"}],\"max_tokens\":1}")

if [ "$DEBUG" = "1" ]; then
  echo "--- raw headers (probe call, key ...${KEY_TAIL}) ---" >&2
  cat "$HDR_FILE" >&2
  echo "---" >&2
fi

if [ "$HTTP_STATUS" != "200" ]; then
  echo "ERROR: Gateway probe call failed (HTTP $HTTP_STATUS) using key ending in ...${KEY_TAIL}." >&2
  echo "Response body:" >&2
  cat "$BODY_FILE" >&2
  echo >&2
  case "$HTTP_STATUS" in
    401|403) echo "This usually means the key is invalid, expired (keys expire <= 90 days), or revoked. Confirm the header uses 'Authorization: Bearer', not x-api-key, then ask your team admin for a new key." >&2 ;;
    429) echo "Rate limited or budget exceeded. If this is a hard budget stop, ask your team admin to raise max_budget." >&2 ;;
    *) echo "Check $GATEWAY_BASE/ui or contact ai-support@cornell.edu if this persists." >&2 ;;
  esac
  exit 2
fi

# Pull headers case-insensitively. curl -D lines look like "Header-Name: value\r"
getheader() {
  awk -v h="$1" 'BEGIN{IGNORECASE=1} $0 ~ "^"h":" {sub(/^[^:]*:[ \t]*/,""); gsub(/\r/,""); print; exit}' "$HDR_FILE"
}

KEY_SPEND="$(getheader 'x-litellm-key-spend')"
KEY_MAX_BUDGET="$(getheader 'x-litellm-key-max-budget')"
RESPONSE_COST="$(getheader 'x-litellm-response-cost')"
MODEL_GROUP="$(getheader 'x-litellm-model-group')"
LITELLM_VERSION="$(getheader 'x-litellm-version')"
RL_REMAIN_REQ="$(getheader 'x-ratelimit-remaining-requests')"
RL_REMAIN_TOK="$(getheader 'x-ratelimit-remaining-tokens')"
RL_LIMIT_REQ="$(getheader 'x-ratelimit-limit-requests')"
RL_LIMIT_TOK="$(getheader 'x-ratelimit-limit-tokens')"

# Compute remaining budget with awk (no python3 dependency -- keeps this
# runnable in the Cowork sandbox, which may not ship python3).
REMAINING_BUDGET=""
if [ -n "$KEY_SPEND" ] && [ -n "$KEY_MAX_BUDGET" ]; then
  REMAINING_BUDGET="$(awk -v m="$KEY_MAX_BUDGET" -v s="$KEY_SPEND" 'BEGIN{printf "%.4f", m - s}' 2>/dev/null || true)"
fi

# --- Step 3: best-effort /key/info (expect 403 for a normal end-user key) --
KEYINFO_FILE="$(mktemp)"
KEYINFO_HDR_FILE="$(mktemp)"
KEYINFO_STATUS=$(curl -sS -D "$KEYINFO_HDR_FILE" -o "$KEYINFO_FILE" -w '%{http_code}' --max-time 15 \
  "$GATEWAY_BASE/key/info" -H "Authorization: Bearer $TOKEN")

KEYINFO_NOTE="not attempted"
BUDGET_RESET_AT=""
TPM_LIMIT=""
RPM_LIMIT=""
if [ "$KEYINFO_STATUS" = "200" ]; then
  if command -v jq >/dev/null 2>&1; then
    BUDGET_RESET_AT="$(jq -r '.info.budget_reset_at // empty' "$KEYINFO_FILE" 2>/dev/null)"
    TPM_LIMIT="$(jq -r '.info.tpm_limit // empty' "$KEYINFO_FILE" 2>/dev/null)"
    RPM_LIMIT="$(jq -r '.info.rpm_limit // empty' "$KEYINFO_FILE" 2>/dev/null)"
  fi
  KEYINFO_NOTE="ok (this key has admin/self-service route access, uncommon for end-user keys)"
elif [ "$KEYINFO_STATUS" = "403" ]; then
  KEYINFO_NOTE="blocked (403) -- normal end-user keys on this gateway are restricted to llm_api_routes only; /key/info, /user/info, and /spend/logs are not reachable. Header data below is the only source."
else
  KEYINFO_NOTE="unexpected status $KEYINFO_STATUS"
fi

# --- Step 4: present -------------------------------------------------------
if [ "$JSON_OUT" = "1" ]; then
  if command -v jq >/dev/null 2>&1; then
    jq -n \
      --arg key_tail "...${KEY_TAIL}" \
      --arg key_spend "$KEY_SPEND" \
      --arg key_max_budget "$KEY_MAX_BUDGET" \
      --arg remaining_budget "$REMAINING_BUDGET" \
      --arg last_response_cost "$RESPONSE_COST" \
      --arg model_group "$MODEL_GROUP" \
      --arg litellm_version "$LITELLM_VERSION" \
      --arg rl_remaining_requests "$RL_REMAIN_REQ" \
      --arg rl_remaining_tokens "$RL_REMAIN_TOK" \
      --arg rl_limit_requests "$RL_LIMIT_REQ" \
      --arg rl_limit_tokens "$RL_LIMIT_TOK" \
      --arg budget_reset_at "$BUDGET_RESET_AT" \
      --arg tpm_limit "$TPM_LIMIT" \
      --arg rpm_limit "$RPM_LIMIT" \
      --arg key_info_status "$KEYINFO_STATUS" \
      --arg key_info_note "$KEYINFO_NOTE" \
      '{key_tail:$key_tail, key_spend_usd:$key_spend, key_max_budget_usd:$key_max_budget,
        remaining_budget_usd:$remaining_budget, last_probe_cost_usd:$last_response_cost,
        model_group:$model_group, litellm_version:$litellm_version,
        rate_limits:{remaining_requests:$rl_remaining_requests, remaining_tokens:$rl_remaining_tokens,
                     limit_requests:$rl_limit_requests, limit_tokens:$rl_limit_tokens},
        key_info_endpoint:{status:$key_info_status, note:$key_info_note,
                            budget_reset_at:$budget_reset_at, tpm_limit:$tpm_limit, rpm_limit:$rpm_limit}}'
  else
    # jq absent (possible in the Cowork sandbox): build JSON with printf.
    # Values here are gateway-controlled numeric/simple tokens; escape backslash
    # and double-quote defensively anyway.
    esc() { printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'; }
    printf '{"key_tail":"...%s","key_spend_usd":"%s","key_max_budget_usd":"%s","remaining_budget_usd":"%s","last_probe_cost_usd":"%s","model_group":"%s","litellm_version":"%s","rate_limits":{"remaining_requests":"%s","remaining_tokens":"%s","limit_requests":"%s","limit_tokens":"%s"},"key_info_endpoint":{"status":"%s","note":"%s","budget_reset_at":"%s","tpm_limit":"%s","rpm_limit":"%s"}}\n' \
      "$(esc "$KEY_TAIL")" "$(esc "$KEY_SPEND")" "$(esc "$KEY_MAX_BUDGET")" "$(esc "$REMAINING_BUDGET")" \
      "$(esc "$RESPONSE_COST")" "$(esc "$MODEL_GROUP")" "$(esc "$LITELLM_VERSION")" \
      "$(esc "$RL_REMAIN_REQ")" "$(esc "$RL_REMAIN_TOK")" "$(esc "$RL_LIMIT_REQ")" "$(esc "$RL_LIMIT_TOK")" \
      "$(esc "$KEYINFO_STATUS")" "$(esc "$KEYINFO_NOTE")" "$(esc "$BUDGET_RESET_AT")" "$(esc "$TPM_LIMIT")" "$(esc "$RPM_LIMIT")"
  fi
  exit 0
fi

# Render a gateway-supplied float as plain decimal money. The gateway returns
# raw floats, so spend arrives as 239.51146575000084 and tiny per-call costs
# arrive in scientific notation (1.3e-05). Both read as noise. Falls back to the
# raw value when it isn't numeric, so a gateway format change can't blank a line
# out. $2 = decimal places (default 4).
fmtmoney() {
  awk -v c="$1" -v p="${2:-4}" 'BEGIN {
    if (c ~ /^[+-]?([0-9]+\.?[0-9]*|\.[0-9]+)([eE][+-]?[0-9]+)?$/) {
      fmt = "%." p "f"; printf fmt, c+0
    } else printf "%s", c
  }'
}

echo "Cornell AI Gateway usage -- key ending in ...${KEY_TAIL}"
echo "-----------------------------------------------------"
if [ -n "$KEY_SPEND" ]; then
  printf 'Spend to date:      $%s\n' "$(fmtmoney "$KEY_SPEND")"
else
  echo "Spend to date:       (not returned by the gateway -- see note below)"
fi
if [ -n "$KEY_MAX_BUDGET" ]; then
  printf 'Max budget:          $%s\n' "$(fmtmoney "$KEY_MAX_BUDGET" 2)"
else
  echo "Max budget:          (no per-key budget configured, or not returned)"
fi
if [ -n "$REMAINING_BUDGET" ]; then
  printf 'Remaining budget:    $%s (computed: max_budget - spend)\n' "$REMAINING_BUDGET"
fi
if [ -n "$RESPONSE_COST" ]; then
  printf 'This check call cost: $%s (the 1-token probe used to read these headers)\n' \
    "$(fmtmoney "$RESPONSE_COST" 6)"
fi
[ -n "$MODEL_GROUP" ] && printf 'Probe model:         %s\n' "$MODEL_GROUP"
[ -n "$LITELLM_VERSION" ] && printf 'Gateway version:     %s\n' "$LITELLM_VERSION"

if [ -n "$RL_REMAIN_REQ$RL_REMAIN_TOK$RL_LIMIT_REQ$RL_LIMIT_TOK" ]; then
  echo
  echo "Rate limits (only present if your key/team has TPM/RPM limits set):"
  [ -n "$RL_LIMIT_REQ" ] && printf '  Requests: %s remaining of %s limit\n' "${RL_REMAIN_REQ:-?}" "$RL_LIMIT_REQ"
  [ -n "$RL_LIMIT_TOK" ] && printf '  Tokens:   %s remaining of %s limit\n' "${RL_REMAIN_TOK:-?}" "$RL_LIMIT_TOK"
else
  echo
  echo "Rate limits: none returned (your key likely has no TPM/RPM cap set)."
fi

echo
echo "Budget reset / TPM / RPM detail (from /key/info): $KEYINFO_NOTE"
if [ "$KEYINFO_STATUS" = "200" ]; then
  [ -n "$BUDGET_RESET_AT" ] && printf '  Budget resets at: %s\n' "$BUDGET_RESET_AT"
  [ -n "$TPM_LIMIT" ] && printf '  TPM limit: %s\n' "$TPM_LIMIT"
  [ -n "$RPM_LIMIT" ] && printf '  RPM limit: %s\n' "$RPM_LIMIT"
fi

echo
echo "Reminders:"
echo "  - Every request also carries a flat \$0.0002 gateway fee on top of token cost (\$2 per 10,000 requests, reduced 10x from \$0.002 on 2026-07-29)."
echo "  - The \$10/mo free tier applies PER TEAM, not per key -- your team may already be past it even if your own spend looks low."
echo "  - Budgets reset at midnight UTC on the configured cadence (daily / weekly-Monday / monthly-1st) set by your team admin."
echo "  - Keys expire in 90 days or less. If this call failed with 401/403, ask your team admin for a fresh key."
