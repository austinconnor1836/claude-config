# Setting up on a new machine

After `git clone` + `./install.sh`, the skills are wired in — but some of them shell out to
tools, and the harness hooks expect a few things to exist. This is the checklist.

## 1. External binaries the skills assume

Install whatever the skills you actually use need. Common ones:

| Tool | Used by | Notes |
|---|---|---|
| `git`, `gh` | commit, verify-ac, PR flows | GitHub CLI authed (`gh auth login`) |
| a JS package manager (`npm`/`pnpm`) | E2E verify flows | matches your test repo |
| an E2E runner (e.g. Playwright) | verify-ac, verify-spec | `npx playwright install` for browsers |
| `ffmpeg` | verify-ac evidence (video → mp4, trim, crop) | evidence gallery is skipped without it |
| `osascript` (macOS) | the Stop notification hook | macOS only — drop the hook on Linux |
| `mpv` | the TTS voice-readback hooks | audio player for spoken clips; routes through virtual/remote audio devices (afplay/ffplay don't) |
| `jq`, `curl` | the TTS hooks + several skills | transcript parsing + OpenAI API calls |

The skills degrade gracefully when a tool is missing (they surface the error), but the
feature won't work until it's installed.

## 2. Secrets — never in this repo

These live in your environment / keychain, not in version control:

- **Model/API keys** (e.g. an OpenAI key for any TTS read-back hook).
  - **TTS voice-readback** (`/tts`, the `speak-*.sh` hooks): put your OpenAI API key in
    `~/.config/openai-tts-key` — a plain text file holding *only* the key,
    `chmod 600 ~/.config/openai-tts-key`. The hooks read it directly and **no-op silently if
    it's absent**, so installing the scripts is safe before the key is provisioned. The same
    key powers both the `/v1/audio/speech` synthesis and the optional `gpt-4o-mini` block
    condensation. Mute without removing the key via `/tts off` or `CLAUDE_TTS_DISABLE=1`.
- **Issue-tracker / cloud auth** — log in with the relevant CLI (`gh auth login`, your
  cloud CLI, etc.) rather than storing tokens.
- **Webhooks / chat integrations** — set as env vars the relevant skill reads.

If a skill needs a secret, it should read it from the environment and fail loudly if it's
absent. Grep the skill's `SKILL.md` for env-var names before first use.

## 3. settings.json

`install.sh` installs `claude/settings.json` only if you don't already have one. Review it:

- `permissions.defaultMode` ships as `acceptEdits` (conservative). Change to
  `bypassPermissions` only if you understand the implications on that machine.
- The only hook wired by default is a macOS desktop notification on turn completion. If you
  port additional harness hooks (e.g. a TTS read-back pipeline), add their `hooks/` scripts
  to this repo and wire them here — `install.sh` symlinks `claude/hooks/*` into place.

If you already had a `settings.json`, merge the pieces you want by hand; the installer won't
clobber it.

## 4. Per-project memory

Memory is intentionally NOT part of this repo (it's codebase-specific). Bootstrap it per
project from `memory/MEMORY.template.md` — see `memory/README.md`.

## 5. Project-specific conventions

`claude/CLAUDE.md` ships with the portable bits (memory system, skill-help convention) and an
empty "Project conventions" section. Fill it in per project, or keep those rules in the
project repo's own `.claude/CLAUDE.md`.
