# Methodology: rich-text status announcements (clipboard HTML vs chat webhook)

> The transferable pattern behind a family of skills that turn machine-readable state
> (open PRs, a story marked ready, the build to test) into a **richly-formatted, hyperlinked
> human announcement** — and either copy it to the clipboard for manual paste or POST it to a
> chat webhook.

## The problem it solves

At hand-off boundaries — "these PRs are ready for review," "this work item is ready for QA,"
"here's the deployed build to test" — someone has to compose a message for a chat channel.
Done by hand it's slow, drifts in format, and the links are easy to get wrong (paste the wrong
PR, link a stale build). The information needed is already in a tracker / CI / VCS API; the
only real work is **assembling it into a consistent, link-rich message** and getting it into
the chat tool with the hyperlinks intact.

So make it a skill: gather the state from the source of truth, render one canonical message
shape, and deliver it — without the agent silently broadcasting to a shared channel.

## Two delivery modes — and why both exist

| Mode | Mechanism | When |
|---|---|---|
| **Clipboard (manual paste)** | Build the HTML, put it on the OS clipboard as the rich-text flavor, tell the user "paste it." | Default. The human stays the sender; nothing is broadcast without them. |
| **Webhook (direct post)** | POST a JSON payload to a chat-tool incoming-webhook URL. | Only when the user explicitly wants the agent to send it. Still confirm the exact text first. |

The split is a **trust boundary**: posting to a shared channel is a shared-visibility action.
A clipboard-builder can never embarrass anyone — the worst case is an unpasted clipboard. A
webhook-poster *can*, so it requires explicit intent AND a show-the-message-and-confirm step
before it fires.

## The clipboard mode: render HTML, not RTF

The non-obvious lesson. To make a chat/notes/mail app render a **hyperlink** on paste, you
must put **HTML** on the clipboard as the `public.html` flavor — not plain text (loses the
link) and **not RTF**. On macOS the tempting `textutil`/RTF path produces RTF that *hangs some
chat and notes apps on paste* — a real, reproduced failure. Write the HTML flavor directly:

```bash
# macOS: hex-encode the HTML and set it as the raw public.html pasteboard flavor.
HTML='<p>Work item <a href="URL">123</a> — three PRs ready for review:</p><ul>…</ul>'
HEX=$(printf '%s' "$HTML" | xxd -p | tr -d '\n')
osascript <<APPLE
set the clipboard to «data HTML${HEX}»
APPLE
```

- Always also **print the message as markdown to the terminal** in a fenced block, so the user
  can see/select the exact text even if the clipboard step is unavailable.
- **HTML-escape every interpolated value** (`&`→`&amp;`, `<`→`&lt;`, …). Titles routinely
  contain `&` or `|`; an unescaped one breaks the markup.
- **macOS-only mechanism.** On other OSes, fall back to plain markdown on stdout and skip the
  clipboard step (or use that OS's clipboard tool with an HTML flavor — `xclip -t text/html`).

## The webhook mode: confirm, then POST

```bash
curl -sS -X POST "$CHAT_WEBHOOK_URL" \
  -H "Content-Type: application/json" \
  -d "$(jq -n --arg t "$MESSAGE" '{text: $t}')"
```

- The webhook URL is a **secret** (anyone holding it can post to the channel) — read it from an
  env var / keychain, never commit it, refer the user to a one-time setup if it's unset.
- **Show the exact message and get explicit approval before POSTing.** A shared channel is not
  a place to send an unreviewed draft.
- Rich formatting (cards, mentions, code blocks) is the *webhook flow's* job to interpret —
  keep the skill's payload simple (`{"text": …}`) and push formatting complexity into the flow.

## One canonical message shape, with a singular/plural fork

Every announcement skill in the family renders **one fixed shape** so the channel reads
consistently. The single recurring subtlety is **list cardinality**:

- **Multiple items (≥2):** a lead sentence ending in a colon, then a bulleted list — one
  hyperlinked entry per item, in a **stable deterministic order** (e.g. a fixed primary entry
  first, then the rest alphabetically, then tooling/infra last). Don't let order wander run to
  run.
- **Exactly one item:** no colon, no bullets — fold the single link into the sentence (the
  noun itself becomes the hyperlink), and flip verb agreement (`are` → `is`).

Hyperlink the work-item / story id to its tracker URL, and each list entry to *its* target
(the PR, the build-results page). Use a **stable, view-independent tracker URL** (an
edit/permalink form), not one that embeds the current sprint/iteration — those rot.

## Don't fabricate precision; surface caveats out-of-band

When an entry can't be resolved cleanly — a PR not yet merged so there's no deployed build, a
build that can't be pinned to the exact merge commit — **say so**, don't invent a plausible
value. Mark it "approximate (latest …)" or "not yet merged — no build yet." Put these caveats
in the terminal output for the human, **not** in the clipboard/webhook payload (the recipient
shouldn't see your bookkeeping).

## Guardrails that define the family

- **Read-only against the source.** These skills *report* state — they never re-run a build,
  change a PR's draft/active status, modify a thread, or trigger a pipeline. Gathering the
  message must have no side effects.
- **Don't open the chat app.** Hand the user a ready clipboard / confirmation; let them choose
  when to switch contexts.
- **Use the canonical title/name verbatim** from the source of truth — no rephrasing,
  truncating, or re-quoting.
- **Filter to the relevant state.** A "ready for review" announcement lists only *active* PRs
  (drop abandoned + already-merged); a "ready to test" announcement lists only the *post-merge*
  builds. Decide the relevant subset explicitly per announcement; don't dump everything linked.
- **Cache lookups within a call.** Resolve any id→name maps once per invocation, not per item.
- **Don't probe readiness.** The announcement assumes the upstream gates already passed (PRs
  out of draft, verification green). Confirming that is a separate concern.

## Adapting to your stack

- **Source of truth** — your tracker (work items + linked-PR relations), VCS (PR status), CI
  (builds per branch/commit). Each announcement variant pulls from one or two of these.
- **id→friendly-name map** — repos, services, components usually have an ugly canonical name
  and a human label the team uses in chat. Keep the map in the skill; fall back to a title-cased
  derivation and flag the fallback so the map can be extended.
- **Clipboard flavor** — macOS `«data HTML…»` via `osascript`; Linux `xclip -selection clipboard
  -t text/html`; Windows a `Set-Clipboard`/`SetText` HTML-format call.
- **Webhook** — your chat tool's incoming-webhook URL in an env var; the payload schema it
  expects (`{text}` for a simple flow, an adaptive-card JSON for richer ones).
- **Stable tracker URL** — the permalink/edit form for a work item, sprint-independent.
