---
name: New skill proposal
about: Propose a new Claude Code skill for this repo
title: "[Skill] <short name>"
labels: ["skill-proposal"]
---

## Skill name

`<kebab-case-skill-name>`

## One-line description

What this skill does and when Claude should invoke it. Will become the `description` in frontmatter.

## Trigger

How does this skill get invoked?

- [ ] Explicit slash command: `/<name> …`
- [ ] Implicit (Claude auto-routes based on user request)
- [ ] Both

## What problem does it solve?

A few sentences on the use case. Why a skill instead of a one-off prompt or a built-in tool?

## External dependencies

- [ ] Calls the Cornell AI Gateway
- [ ] Calls a third-party API (which?)
- [ ] Requires a specific MCP server
- [ ] Requires shell tools (`jq`, `curl`, etc.)
- [ ] Other (describe)

## Existing overlap

Does this duplicate any skill already in the catalog? Any built-in Claude Code tool it would replace or complement?

## Draft outline (optional)

Rough step-by-step of what the skill body would do.
