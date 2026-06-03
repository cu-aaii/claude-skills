# Cornell AI Hub: Claude Code Skills

A small collection of [Claude Code](https://docs.claude.com/en/docs/claude-code/overview) skills published by the Cornell AI Hub. Skills here are designed to work with the Cornell AI Gateway (LiteLLM-fronted) and follow Anthropic's [Agent Skills](https://docs.claude.com/en/docs/agents-and-tools/agent-skills) format.

## What is a skill?

A **skill** is a folder containing a `SKILL.md` file with YAML frontmatter:

```yaml
---
name: my-skill
description: One-line description used by Claude to decide when to invoke this skill.
---

# Skill body

Step-by-step instructions Claude follows when the skill is invoked...
```

When the skill folder is placed in a [skills directory](https://docs.claude.com/en/docs/claude-code/skills) Claude Code knows about, the user can invoke it with `/my-skill …` or Claude will route to it automatically when the request matches the description.

## Available skills

| Skill | Description | Author |
|---|---|---|
| [`gemini-search`](gemini-search/README.md) | Grounded web search via Gemini + Google Enterprise Web Search, called through the Cornell AI Gateway. Returns Gemini's answer with inline citations and Search Suggestions. | [@jaichandnani](https://github.com/jaichandnani) |

## Install a skill (Claude Code)

Pick the install scope:

- **Personal (user-level):** `~/.claude/skills/`
- **Project-level:** `.claude/skills/` in your repo

Then drop the skill folder in:

```bash
# Personal install
git clone https://github.com/cu-aaii/claude-skills.git /tmp/cu-claude-skills
cp -r /tmp/cu-claude-skills/gemini-search ~/.claude/skills/

# Or a sparse one-skill grab without cloning the whole repo:
mkdir -p ~/.claude/skills/gemini-search
curl -sSL https://raw.githubusercontent.com/cu-aaii/claude-skills/main/gemini-search/SKILL.md \
  -o ~/.claude/skills/gemini-search/SKILL.md
```

Restart Claude Code (or run `/skills` to confirm it loaded).

## Cornell prerequisites

Most skills in this repo call the **Cornell AI Gateway** (`https://api.ai.it.cornell.edu`) and require:

- A Cornell AI Gateway key. Set it as `ANTHROPIC_AUTH_TOKEN`, or store it where the skill can find it. The `gemini-search` skill resolves the key from the environment, then the macOS Keychain (`cornell-ai-gateway`), then `~/.config/cornell-ai-helper/config.toml`, so it works in the CLI, on a managed Mac, and in an isolated Linux VM. See [`gemini-search/README.md`](gemini-search/README.md#token-resolution).
- `CLAUDE_CODE_DISABLE_EXPERIMENTAL_BETAS=1` (required for the LiteLLM-fronted gateway).
- Cornell network or VPN access if any skill ever calls campus-only endpoints (none currently).

The gateway uses **`Authorization: Bearer <key>`**, not `x-api-key`. Model names accept both Cornell-prefixed forms (`anthropic.claude-4.6-sonnet`) and native names (`claude-opus-4-7`). Some skills use Cornell-specific model aliases (e.g., `google-enterprise-web-search`); see each skill's `SKILL.md`.

Cornell gateway docs: see your local `Cornell/Documentation/AI-API-GATEWAY.md` if you have access, or the AI Hub team for onboarding.

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md) for skill format expectations, naming conventions, and the proposal flow.

If you have an idea for a new skill, [open an issue](../../issues/new/choose) using the **New skill proposal** template before opening a PR.

## License

[MIT](LICENSE). Skills here are intended to be useful to other Claude Code users; the Cornell-gateway specifics are configurable.

## Maintainers

- Cornell AI Hub
- Skill authors are credited in each skill's `SKILL.md` body where relevant.
