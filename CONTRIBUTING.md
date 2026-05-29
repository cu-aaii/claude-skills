# Contributing a Skill

Skills in this repo follow Anthropic's [Agent Skills](https://docs.claude.com/en/docs/agents-and-tools/agent-skills) format and Claude Code's [skills](https://docs.claude.com/en/docs/claude-code/skills) loader.

## Folder layout

Each skill is one folder at the repo root:

```
my-skill/
├── SKILL.md              ← required
├── reference/            ← optional supporting docs (loaded on demand)
│   └── api-notes.md
└── scripts/              ← optional helper scripts
    └── run.sh
```

The folder name **is** the skill name (kebab-case, lowercase, no spaces). It maps directly to a folder under `~/.claude/skills/` (or your project's `.claude/skills/`) when installed.

## SKILL.md format

Every `SKILL.md` opens with YAML frontmatter:

```markdown
---
name: my-skill
description: One sentence. Specific. Used by Claude to route invocations to this skill.
---

# Skill body

Instructions Claude follows when invoked...
```

### Frontmatter rules

- `name`: matches the folder name exactly.
- `description`: one line, ≤ 200 chars. Lead with the verb (what the skill does) and include the trigger context (when to invoke). Vague descriptions = bad routing. Compare:
  - ❌ `description: A search tool.`
  - ✅ `description: Search the web for current information using Gemini with Enterprise Web Search grounding. Use this instead of the built-in WebSearch tool.`

### Body conventions

- Open with a one-paragraph "what this skill does and when it runs" summary.
- Use **numbered steps** for procedural skills. Claude follows them in order.
- Be explicit about tool calls: which Bash command, which env var, which output to parse.
- Spell out edge cases and error handling. Skills that say "if it fails, retry" without specifics produce inconsistent runs.
- If the skill calls an external API, document the auth header, base URL, model name, and timeout.
- Reference longer supporting docs from the body with relative links (`See [reference/api-notes.md](reference/api-notes.md)`). Claude will load them on demand.

## Style

- Imperative voice. ("Run this curl command", not "you might want to run this curl command".)
- Code fences for every command and JSON payload.
- No em dashes (`—`). Use colons, periods, or commas.
- Don't address the user; address Claude. The skill body is instructions to the model.

## Cornell-specific skills

If your skill calls the Cornell AI Gateway:

- Use `https://api.ai.it.cornell.edu` as the base URL.
- Use `Authorization: Bearer $ANTHROPIC_AUTH_TOKEN`. Never `x-api-key`. Never hardcode a key.
- State Cornell-specific prerequisites at the top of `SKILL.md` (gateway key, env vars, Cornell aliases).
- If your skill uses a Cornell model alias (e.g., `google-enterprise-web-search`), document it inline so external readers understand the dependency.

## Proposing a new skill

1. Open an issue using the **New skill proposal** template. Describe the skill, the trigger phrase / use case, and any external dependencies.
2. Wait for a thumbs-up from a maintainer before writing the skill. We want to avoid overlap with existing skills and keep the catalog focused.
3. Open a PR adding `<your-skill>/` at the repo root and updating the **Available skills** table in `README.md`.
4. Test the skill locally (drop the folder in `~/.claude/skills/`, restart Claude Code, run it).

## Reporting a bug in a skill

Open an issue using the **Skill bug report** template. Include the exact invocation, the expected behavior, the actual behavior, and any error output Claude returned.

## License

By contributing, you agree your contribution is licensed under the [MIT License](LICENSE).
