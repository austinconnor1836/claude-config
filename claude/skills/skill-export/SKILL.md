---
name: skill-export
description: Bundle a Claude Code skill or slash command into a single self-contained install packet (markdown) and copy it to the clipboard, so another agent on another machine can recreate it. Discovers the transitive closure of the skill's files — command/SKILL.md + referenced hooks + bin scripts + settings.json hook wiring — and surfaces external dependencies (binaries, secrets) that must be provided separately. Triggers on "/skill-export <name>", "export this skill", "transfer the X skill to another machine", "bundle a skill", "package a skill for another agent". NOT for transferring conversation context (that's /handoff).
---

# /skill-export

Package a skill/command into one paste-ready install packet and put it on the clipboard.

## Arguments

`$ARGUMENTS` is the skill or command name to export (with or without a leading slash), e.g. `dictate`, `/dictate`, `to-obsidian`.

- A name resolves to `~/.claude/skills/<name>/SKILL.md` (whole dir is bundled) or, failing that, `~/.claude/commands/<name>.md`.
- If empty, ask which skill to export and stop.

## Steps

1. Run the generator, capturing the packet to a temp file AND the clipboard:

   ```bash
   name="${ARGUMENTS#/}"
   out="/tmp/skill-export-$name.md"
   ~/.claude/bin/skill-export "$name" > "$out" && pbcopy < "$out"
   ```

   (`pbcopy` is macOS; on Linux substitute `xclip -selection clipboard` or `wl-copy`.)

2. If the generator exits non-zero, report its stderr verbatim (likely "not found") and stop — do not fabricate a packet.

3. On success, report concisely:
   - The packet path (`/tmp/skill-export-<name>.md`) and that it's **on the clipboard**.
   - The count of bundled files.
   - Any **External dependencies** the packet lists (binaries to install, secret files to recreate by hand) — call these out explicitly so the user knows what the receiving agent still needs.
   - Whether a **settings.json merge** snippet is included.

4. Tell the user to paste the clipboard into the other agent's chat (or run the one-shot installer block at the bottom of the packet on the target machine).

## Notes

- Secrets are **never** included. Anything matching key/token/secret/password/credential/`.pem`/`.env`, or living outside `~/.claude`, is listed as an external dependency for the user to recreate by hand on the target.
- The packet is self-describing: it carries a "Receiving agent — do this" checklist, each file with its exact path + mode, a settings.json merge snippet, an external-deps checklist, and a base64 one-shot installer that's robust against any file content.
- This exports a *capability*. For transferring *conversation context* use `/handoff`.
