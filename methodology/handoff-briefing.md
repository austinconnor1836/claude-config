# Methodology: the cold-start handoff briefing

> Implemented by `claude/skills/handoff`.

## The problem it solves

A long conversation accrues context that lives nowhere but in the transcript: decisions
reached, paths already tried and abandoned, the exact half-finished tool call, the branch
name, the reason the obvious approach won't work. When that conversation ends — context
window exhausted, the user steps away, the work passes to a different agent — all of it is
lost unless someone writes it down. A fresh session that "reads the transcript to catch up"
is slow, unreliable, and re-derives dead ends the previous session already ruled out.

A handoff briefing is the durable, self-contained artifact that lets a **zero-context reader
pick up cold** and act immediately — without replaying the source conversation.

## The core distinction: outward-facing vs inward-facing

Two superficially-similar artifacts are actually opposites, and conflating them produces a
useless document:

| | Handoff | Checkpoint |
|---|---|---|
| Reader | A **new** agent with zero context | **Future you**, replaying this same thread |
| Assumes | Nothing — must be self-contained | The JSONL transcript is available to re-read |
| Shape | A briefing organized by *next-agent need* | A resume-marker pointing back into the thread |
| Fails when | It leans on context only the transcript holds | It re-explains things the transcript already says |

A handoff that says "continue where we left off" is broken — the reader has no "we." Write
for someone who has never seen the conversation.

## What a good handoff must contain

Organize by **what the next agent needs to act**, never chronologically. The reader's first
question is "what do I do?", not "what happened?".

1. **Goal** — one line. The objective the next session is driving toward.
2. **Context** — 2-4 lines. Enough surrounding system / stakeholder / constraint that the
   reader doesn't *misread* the goal. Not a history.
3. **Done** — concrete, verifiable bullets: `path:line`, commit hash, PR/issue number, exact
   tool result. Not "made progress on the parser" — "added `parseHeader()` at
   `src/parse.ts:42`, tested green."
4. **In flight** — what is mid-execution right now: files partially edited, a paused tool
   call, an external job awaiting a response. Name the exact state so the next agent doesn't
   double-apply or clobber it.
5. **Next** — an ordered list of concrete actions. The **first item must be unambiguous
   enough to start on without reading the rest.**
6. **Gotchas** — the highest-value section. Dead ends already explored, approaches that
   *look* right but fail (and why), constraints easy to miss, sibling conventions to respect.
   This is what saves the next session from re-burning the hours the last one spent.
7. **Key artifacts** — branch names, PR/work-item IDs, file paths, URLs, log paths, external
   IDs. The lookup table the next agent will reach for.

Optional, only when relevant: **Open questions** (decisions the human must make) and a
**Loaded-context summary** (only if the conversation pulled in something — a mined corpus, a
watched video, a large doc — that the next session can't cheaply re-derive).

## The non-negotiables

- **The author composes it, not the user.** The user is handing off because they're done
  thinking about this thread. Interrogating them defeats the purpose. You hold the context;
  you write the brief.
- **Concrete refs beat prose.** `src/foo/bar.ts:42` and `PR #1234` are worth more than "the
  auth helper we discussed earlier." Every vague reference is a re-derivation cost.
- **Gotchas are mandatory when they exist.** A handoff that omits the dead ends silently
  signs the next session up to repeat them.
- **No secrets.** Tokens, PATs, MFA codes, webhook URLs, connection strings stay out. If the
  next session needs a secret, name the env var or keychain entry — never the value.
- **Don't pad to comply.** If there's no real in-flight task, say so and suggest a checkpoint
  (or nothing) instead. A brief with empty "In flight" and "Next" is noise.
- **Self-containment over completeness.** Include a pointer back to the source transcript as a
  *fallback*, not as the contract. If the reader has to open the transcript to function, the
  brief failed.
- **Terse and scannable.** It's read by a model and skimmed by a human under time pressure.
  No emojis, no decorative headers, no chronological retelling.

## Why this shape (the failure modes it prevents)

- **Chronological retelling** ("we tried X, then Y, then Z") forces the reader to reconstruct
  current state from a narrative. Need-ordered sections hand them the state directly.
- **Vague references** assume shared memory the new reader lacks; concrete IDs/paths don't.
- **Buried next-action** makes the reader parse the whole document before they can start;
  an action-first "Next" lets them begin on line one.
- **Omitted gotchas** are the single most expensive failure — the next session pays the full
  cost of every dead end again.

## Adapting to your stack

The skill writes the brief to a per-project handoffs directory and stamps it with a pointer
to the source conversation file. Substitute your own work-item/issue tracker IDs, branch
conventions, and artifact references in the "Key artifacts" section — the *structure* (Goal /
Context / Done / In flight / Next / Gotchas / Key artifacts) is stack-independent. The named
lineage ("Pocock-style agent handoff") refers to a pattern articulated in the AI-tooling
community; the principle stands on its own regardless of attribution.
