---
name: audit
description: "Alias for /conventions-audit — the lightweight, mid-development conventions check on the most-recently-active worktree's changes. Triggers on `/audit`, \"audit my changes\", \"audit this\". Delegates entirely to /conventions-audit; see that skill for arguments and behavior. NOT a security audit, NOT the work-item-scoped publish gate."
allowed-tools: Skill
---

`/audit` is a short alias for `/conventions-audit`.

Invoke the `conventions-audit` skill via the Skill tool, passing through any arguments
verbatim (including `help`/`--help`/`-h`/`?`, which `conventions-audit` handles per the global
skill-help convention). Do not reimplement anything here — the canonical logic, arguments, and
guardrails all live in `conventions-audit/SKILL.md`.
