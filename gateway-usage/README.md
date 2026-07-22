# gateway-usage

A Claude skill that lets a Cornell AI Gateway user check their **real-time spend and remaining budget** against their LiteLLM virtual key, without leaving Claude.

## What it does

Runs a single cheap (~1-token) completion call against the gateway and reads the spend/budget figures back from the `x-litellm-*` response headers that LiteLLM attaches to every response:

- **Spend to date** (`x-litellm-key-spend`)
- **Max budget** (`x-litellm-key-max-budget`)
- **Remaining budget** (computed `max_budget - spend`)
- Per-call cost, gateway version, and TPM/RPM limits when present

It then reminds the user of the two things people miss: the flat **$0.002 per-request** fee, and that the **$10/mo free tier is per team, not per key**.

## Why headers instead of an API endpoint

On the Cornell gateway, normal end-user keys are scoped to `llm_api_routes` only, so the LiteLLM management endpoints (`/key/info`, `/user/info`, `/spend/logs`) return `403`. Response headers on a live completion call are the only self-service usage data available to an end-user key. The skill still probes `/key/info` in case a key has broader access, but treats the `403` as expected. Exact budget-reset date and rate-limit detail live in the admin UI at `https://api.ai.it.cornell.edu/ui`.

## Install

Copy the `gateway-usage/` folder into your Claude skills directory (e.g. `.claude/skills/gateway-usage/`), or install it via the Cornell org plugin. Then invoke it by asking Claude something like "check my gateway usage" or "how much have I spent."

## Key resolution

The key is resolved in this order (first hit wins), matching the `gemini-search` skill so one file works everywhere:

1. `$ANTHROPIC_AUTH_TOKEN` (or `$OPENAI_API_KEY`) — Claude Code CLI
2. macOS Keychain, service `cornell-ai-gateway` — managed Mac
3. `gateway_key` in `cornell-ai-helper/config.toml` (`$CORNELL_AI_HELPER_CONFIG`, `~/.config/...`, `/etc/...`)
4. Cowork sandbox mount: `~/mnt/.local-plugins/marketplaces/org-provisioned/cornell-extras/config.toml`

The key is never printed; output truncates to the last 4 characters.

## Where it runs

| Environment | Works? | Key source |
|---|---|---|
| Claude Code CLI (terminal) | Yes | env var / Keychain / config |
| Claude Desktop + in-app Code tab (managed Mac/Windows) | Yes | Keychain / helper config.toml |
| Managed Cowork (Linux sandbox) | **No (as built)** | endpoint holds no gateway key |

This skill reads spend from live response headers, so it needs a gateway key and `curl` **on the endpoint**. That holds in the CLI and the in-app Code tab. It does **not** hold in the Cornell managed-Cowork sandbox, where the gateway credential lives server-side in the MCP and the endpoint has no key or curl path (the same reason web search there uses a server-side MCP tool rather than a direct gateway call). Supporting Cowork would require an equivalent server-side MCP tool that returns spend; until then, Cowork users should check the admin UI at `https://api.ai.it.cornell.edu/ui`.

Dependencies: `curl`, `awk`, `sed`, `mktemp` (present on macOS and Linux). `python3` is not required; `jq` is optional and used only by `--json`.

## Usage

```bash
bash gateway-usage/usage.sh            # human-readable summary
bash gateway-usage/usage.sh --json     # machine-readable JSON
bash gateway-usage/usage.sh --debug    # also dump raw response headers to stderr
```

Exit codes: `0` ok, `1` no key found, `2` gateway call failed, `3` help.

## License

MIT (see repository `LICENSE`).
