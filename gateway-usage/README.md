# gateway-usage

Checks a Cornell AI Gateway (LiteLLM) virtual key's real-time spend and remaining budget. Claude invokes this automatically when you ask about your usage, spend, cost, or remaining budget; see [SKILL.md](SKILL.md) for the full trigger/behavior spec Claude follows.

## Why this exists

Normal end-user Cornell AI Gateway keys are restricted to `llm_api_routes` only. Calling `/key/info`, `/user/info`, or `/spend/logs` returns a 403, so there's no documented self-service endpoint for spend or budget. The only usage data available to an end-user key comes from `x-litellm-*` response headers on a live completion call. `scripts/usage.sh` automates that: it makes one minimal (1-token) completion call, parses the spend/budget/rate-limit headers, computes remaining budget, and still attempts `/key/info` as a bonus in case your key has broader access.

## Usage

```bash
scripts/usage.sh              # human-readable summary
scripts/usage.sh --json       # machine-readable output
scripts/usage.sh --debug      # also dumps raw response headers to stderr
```

Example output:

```
Cornell AI Gateway usage -- key ending in ...a1b2
-----------------------------------------------------
Spend to date:      $3.4200
Max budget:          $10.0000
Remaining budget:    $6.5800 (computed: max_budget - spend)
This check call cost: $0.0021 (the 1-token probe used to read these headers)
Probe model:         anthropic.claude-4.5-haiku
Gateway version:     1.93.0

Rate limits: none returned (your key likely has no TPM/RPM cap set).

Budget reset / TPM / RPM detail (from /key/info): blocked (403) -- normal end-user keys on this gateway are restricted to llm_api_routes only; /key/info, /user/info, and /spend/logs are not reachable. Header data below is the only source.

Reminders:
  - Every request also carries a flat $0.002 gateway fee on top of token cost (since 2026-01-01).
  - The $10/mo free tier applies PER TEAM, not per key -- your team may already be past it even if your own spend looks low.
  - Budgets reset at midnight UTC on the configured cadence (daily / weekly-Monday / monthly-1st) set by your team admin.
  - Keys expire in 90 days or less. If this call failed with 401/403, ask your team admin for a fresh key.
```

## Setup

No setup required beyond a Cornell AI Gateway key reachable through one of these sources (first hit wins):

1. `$ANTHROPIC_AUTH_TOKEN` (or `$OPENAI_API_KEY` as a fallback) — Claude Code CLI
2. macOS Keychain, service `cornell-ai-gateway`, account `$(id -un)` — managed Mac
3. `gateway_key` field in a `cornell-ai-helper` config.toml: `$CORNELL_AI_HELPER_CONFIG`, `$XDG_CONFIG_HOME/cornell-ai-helper/config.toml` (default `~/.config/cornell-ai-helper/config.toml`), or `/etc/cornell-ai-helper/config.toml`
4. Cowork sandbox plugin mount config.toml

The gateway key is never printed in full; output always truncates to the last 4 characters.

### Dependencies

`curl`, `awk`, `sed`, `mktemp` — present on macOS, Linux, and the Cowork sandbox. `jq` is optional and only used for `--json` (the script falls back to building JSON with `printf` if `jq` is absent). No `python3` dependency.

### Where this runs

- **Claude Code CLI (terminal):** full support.
- **Claude Desktop / in-app Code tab on a managed Mac or Windows box:** full support, via the Keychain or config.toml fallbacks.
- **Managed Cowork (isolated Linux sandbox):** not supported. Cowork holds no client-side gateway key or `curl` path to the gateway; this would need a server-side MCP tool instead. Use `https://api.ai.it.cornell.edu/ui` directly.

## Exit codes

| Code | Meaning |
|---|---|
| 0 | Success |
| 1 | No gateway key found in any of the 4 sources |
| 2 | Gateway call failed (non-200 on the probe request) |
| 3 | `-h`/`--help` invoked |

## Caveats this skill always surfaces

- The $10/mo free tier is **per team**, not per key.
- Every request costs a flat **$0.002** on top of token cost, including failed requests.
- Keys expire in 90 days or less.
- `/key/info`, `/user/info`, and `/spend/logs` are blocked (403) for normal end-user keys; header data is the only source of truth for this gateway.

See [SKILL.md](SKILL.md) for the full behavior spec, including key-safety rules and how Claude should present results.
