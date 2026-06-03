# gemini-search

Grounded web search for Claude Code, run through the Cornell AI Gateway. The skill sends your query to Gemini with Google's **Enterprise Web Search** grounding, then returns Gemini's answer with inline citations, Google Search Suggestions, and a numbered source list.

This README is the human-facing guide. The machine-facing instructions Claude actually follows live in [`SKILL.md`](SKILL.md).

## What it does

When you type `/gemini-search <query>` (or when Claude decides it needs current web information), the skill:

1. Turns your request into a focused search query.
2. Resolves your Cornell AI Gateway token (see [Token resolution](#token-resolution)).
3. POSTs to the gateway's `/chat/completions` endpoint with the `enterpriseWebSearch` tool enabled.
4. Parses the grounding metadata and renders:
   - The **Grounded Result** (Gemini's answer), shown as-is.
   - Inline citation markers (`[1]`, `[2]`) tied to specific claims.
   - **Search Suggestions** (the related queries Google returns).
   - A **Sources** list with each source's title, domain, and full redirect URI.

It is meant as a drop-in replacement for Claude Code's built-in `WebSearch`, with citations and a curated enterprise index.

## How it works

```
/gemini-search "<query>"
        │
        ▼
  resolve token  ──►  env var  →  macOS Keychain  →  config.toml  →  error
        │
        ▼
  POST https://api.ai.it.cornell.edu/chat/completions
       model: google-enterprise-web-search
       tools: [{ enterpriseWebSearch: {} }]
        │
        ▼
  OpenAI Chat Completions JSON + vertex_ai_grounding_metadata
        │
        ▼
  Grounded Result + [n] inline citations + Search Suggestions + Sources
```

The endpoint returns standard OpenAI-style JSON. The grounding payload (`vertex_ai_grounding_metadata`) carries `webSearchQueries`, `groundingChunks` (the sources), and `groundingSupports` (which span of text maps to which source). The skill uses those to build the inline citations.

## Prerequisites

- A **Cornell AI Gateway key**. The gateway is LiteLLM-fronted, so it uses `Authorization: Bearer <key>`, **not** `x-api-key`.
- `CLAUDE_CODE_DISABLE_EXPERIMENTAL_BETAS=1` in the environment Claude Code runs in (required for the LiteLLM-fronted gateway).
- Network access to `https://api.ai.it.cornell.edu`.

## Token resolution

The skill resolves the gateway key from the first source that has it, so one skill file works across the CLI, a managed Mac, and an isolated Linux VM (for example, Cowork, which does not inject `$ANTHROPIC_AUTH_TOKEN` into its VM shell):

| Order | Source | Where |
|---|---|---|
| 1 | Environment variable | `$ANTHROPIC_AUTH_TOKEN` |
| 2 | macOS Keychain | service `cornell-ai-gateway`, account `$(id -un)` |
| 3 | Config file | `gateway_key` in `$CORNELL_AI_HELPER_CONFIG`, then `$XDG_CONFIG_HOME/cornell-ai-helper/config.toml` (default `~/.config/cornell-ai-helper/config.toml`), then `/etc/cornell-ai-helper/config.toml` |
| 4 | Cowork sandbox mount | `gateway_key` in `$HOME/mnt/.local-plugins/marketplaces/org-provisioned/cornell-extras/config.toml` |

If none of these yields a token, the skill stops with a clear error naming the locations checked. Non-Cornell users only need source 1; sources 2 through 4 probe silently and no-op when absent.

The Keychain and config locations match what the Cornell AI Gateway install helper writes, so on a managed endpoint the skill picks up the key with no extra setup. Source 4 is the **Cowork** path: the Cowork tab runs in an isolated VM that cannot reach the host environment, Keychain, or home directory, but the `cornell-extras` plugin directory is mounted read-only into the VM at the path above. The install helper writes the key into that plugin directory on the host so the skill can read it from inside the sandbox. This is the only one of the four sources a Cowork session can reach.

## Install (Claude Code)

Pick a scope and drop the folder in:

```bash
# Personal (user-level)
git clone https://github.com/cu-aaii/claude-skills.git /tmp/cu-claude-skills
cp -r /tmp/cu-claude-skills/gemini-search ~/.claude/skills/

# Or a single-skill grab without the whole repo
mkdir -p ~/.claude/skills/gemini-search
curl -sSL https://raw.githubusercontent.com/cu-aaii/claude-skills/main/gemini-search/SKILL.md \
  -o ~/.claude/skills/gemini-search/SKILL.md
```

Restart Claude Code (or run `/skills` to confirm it loaded), then set your token by any of the three methods above and run `/gemini-search test query`.

On Cornell-managed devices, the skill ships inside the Claude Desktop packages and is installed by Jamf (Mac) or SCCM (Windows); end users do not install it by hand.

## The Cornell model alias

The skill calls `model: google-enterprise-web-search`, a Cornell-specific alias in the gateway's `claude_3p_apps` model group. (It replaced the older `google.gemini-2.5-flash` alias, which still resolves but should not be used in new copies.) An external, non-Cornell gateway would need its own equivalent grounding-capable model name here.

## Example output

```
Cornell University is a private Ivy League research university and New York's
federal land-grant institution.[1][2]

## Search Suggestions
- Cornell University history
- Is Cornell public or private

## Sources
[1] wikipedia.org (wikipedia.org)
    https://vertexaisearch.cloud.google.com/grounding-api-redirect/AUZIY...
[2] cornell.edu (cornell.edu)
    https://vertexaisearch.cloud.google.com/grounding-api-redirect/AUZIY...
```

## Troubleshooting

| Symptom | Likely cause | Fix |
|---|---|---|
| `401 Unauthorized`, or "No Cornell AI Gateway token found" (Claude Code / Code tab) | No token on sources 1 through 3 | Set `$ANTHROPIC_AUTH_TOKEN`, add the key to the macOS Keychain (`cornell-ai-gateway`), or write `gateway_key` to `~/.config/cornell-ai-helper/config.toml` |
| Same error in the **Cowork tab** specifically | The sandbox VM cannot see the host env, Keychain, or home; only source 4 (the plugin mount) reaches it | Ensure the install helper has written `gateway_key` into the `cornell-extras` plugin directory on the host, so it appears in the VM at `$HOME/mnt/.local-plugins/marketplaces/org-provisioned/cornell-extras/config.toml` |
| `403 Forbidden` | Wrong auth scheme or model name | Confirm the header is `Authorization: Bearer` (not `x-api-key`) and the model is `google-enterprise-web-search` |
| Answer returns but no citations or Search Suggestions | Response was streamed; some gateways drop grounding metadata in streaming mode | The skill does not stream. If you adapted it, remove `"stream": true` |
| `--max-time` timeout | Slow grounding round-trip | Keep `--max-time 90`; retry once |

## Compliance

This skill uses Web Grounding for Enterprise (`enterpriseWebSearch`), governed by Google's Service Specific Terms (§20(k) as modified by §20(l)). Grounded Results, Search Suggestions, and Links must be shown together and not harvested for other purposes. The full requirements are in the "Compliance notes" section of [`SKILL.md`](SKILL.md). Read those before adapting the skill for other uses.

## Canonical source and deployment

This file in `cu-aaii/claude-skills` is the **single source of truth** for `gemini-search`. Going forward, endpoint deployment should **fetch the skill from this repo at a pinned ref**, not vendor and hand-copy it. That gives one file, version tracking, and no drift across machines.

### Deploy by fetching a pinned ref (recommended)

Both the macOS (Jamf) and Windows (SCCM) deploy steps fetch the same file into the endpoint's org-plugin source, then let Claude Desktop materialize it into the Cowork cache:

```bash
# Pin to a reviewed tag (bump deliberately for change control); avoid live `main` on fleet.
REF="gemini-search-v1.1"
DEST="/Library/Application Support/Claude/org-plugins/cornell-extras/skills/gemini-search"  # macOS system source
mkdir -p "$DEST"
curl -fsSL "https://raw.githubusercontent.com/cu-aaii/claude-skills/${REF}/gemini-search/SKILL.md" -o "$DEST/SKILL.md"
```

```powershell
# Windows (SCCM) equivalent. $Dest is the Windows org-plugin source (confirm exact path on a Windows box).
$Ref  = "gemini-search-v1.1"
$Dest = "$env:ProgramData\Claude\org-plugins\cornell-extras\skills\gemini-search"
New-Item -ItemType Directory -Force -Path $Dest | Out-Null
Invoke-WebRequest -UseBasicParsing "https://raw.githubusercontent.com/cu-aaii/claude-skills/$Ref/gemini-search/SKILL.md" -OutFile "$Dest\SKILL.md"
```

Guardrails: pin to a **tag/commit**, not `main`; require **PR review / branch protection** on this repo before it feeds the fleet (a commit here becomes fleet-impacting); allow endpoint egress to `raw.githubusercontent.com` at deploy time. The per-user gateway key is **not** in this repo: it stays in the OS keychain and is mirrored locally at runtime.

### Downstream copies (legacy, being retired)

These vendored copies exist for now and must stay byte-identical to this file until deployment fully switches to the fetch model above; verify with `md5`/`md5sum`:

- `ai-cli-workspace/.claude/skills/gemini-search/SKILL.md` and `.claude/commands/gemini-search.md`
- `cu-aaii/claude-desktop-packages-3p/litellm-api-gateway/{macos,windows,windows-slim}/payload/plugins/cornell-extras/skills/gemini-search/SKILL.md`

## Credits

Original skill author: **Jai Chandnani** ([@jaichandnani](https://github.com/jaichandnani)), Cornell AI Hub.
