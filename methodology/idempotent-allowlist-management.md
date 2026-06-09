# Methodology: idempotent allowlist management (read-add-never-overwrite)

> The transferable pattern behind a skill that re-adds your current value (an IP, a key, an
> origin) to a shared allowlist that some other process keeps resetting — without ever
> clobbering entries you don't own, and without piling up stale copies of your own.

## The problem it solves

Some resources sit behind an **allowlist** you must be on to use them — a firewall IP rule
set, a CORS origin list, an SSH `authorized_keys`, an API key allowlist, a "permitted
callers" config. Two things conspire to lock you out:

1. **A baseline keeps wiping it.** An infrastructure re-deploy, a config-management run, or
   an IaC apply re-applies the *declared* allowlist and erases anything that was added by
   hand. Your entry is intentionally **not** in the declared baseline — it's a per-developer,
   often-ephemeral value that has no business being committed — so it must be re-applied at
   runtime, not baked into the source of truth.
2. **Your own value rotates.** A dynamic IP, a rotated key, a new laptop — the *thing* you
   need allowlisted changes, so yesterday's entry is now stale and useless.

The naive fix — "set the allowlist to `[my value]`" — is a disaster: it **overwrites
everyone else's entries**. The correct fix is a disciplined **read-modify-write** that treats
the allowlist as a shared set you contribute one element to.

## The core discipline: read → drop-mine → add → write the union

Most allowlist-write APIs **replace the entire set** (`--ip-range-filter`, a full
`authorized_keys` file write, a PUT of the whole origins array). So every change must be:

1. **Read** the current set.
2. **Drop your own previous/duplicate entry** (and only yours).
3. **Append your current value.**
4. **Write the union back.**

Everything you didn't put there — other developers' entries, office ranges, the
"allow-internal-services" wildcard, baseline rules — is **preserved by construction**,
because you only ever removed your own.

```
current  = read_allowlist()
kept     = current  minus  my_current_value   # de-dupe: don't double-add
kept     = kept     minus  my_last_added       # only if it rotated (see below)
write_allowlist(kept + [my_current_value])
```

## Track the last value you added, to replace the stale one

Idempotency on *your own* entry has a subtlety: when your value **rotates**, naive append
leaves the old one behind forever, and the allowlist slowly fills with dead entries you can
no longer recognize as yours.

The fix is a tiny **state file** that records the **last value this tool added**:

- On **add**: read the state file. If the recorded last-added value differs from your
  *current* value, remove the recorded one too (it's your stale entry) before writing. Then
  overwrite the state file with your current value.
- On **remove** (cleanup before stepping away / handing off the machine): remove the recorded
  last-added value and clear the state file.

This makes the tool **self-cleaning across rotations**: a new value automatically displaces
the previous one *you* added, while never touching anyone else's — because the state file
scopes "mine" precisely to the single entry this tool is responsible for.

```
state_file = ~/.local/share/<app>/<allowlist>-last-added   # remembers MY last entry
prev       = read(state_file)        # the value I added last time, or empty
# during add, drop `prev` from the set only if prev != my_current_value (it rotated)
# after a successful add, write my_current_value back to state_file
```

## The three modes

A complete allowlist-management skill offers:

- **add** *(default)* — append your current value to every target. Idempotent: skips targets
  that already have it; removes the value the tool last added if yours has since rotated.
- **status** — read-only; report which targets currently allow your value. No changes.
- **remove** — remove the value the tool last added (clean exit before handing off the
  machine). Accept an explicit value to remove a specific one.

Accept an explicit value argument so the user can operate on something other than the
auto-detected current value.

## Guardrails that matter

- **Scope guard — refuse to run against the wrong environment.** This pattern is for the
  *development* environment's allowlist. Assert the active target/subscription/profile is the
  intended one **before any write**, and hard-abort otherwise. Never let a "re-add my IP"
  routine touch a shared test or production allowlist. The guard is non-negotiable: a wrong
  write here is a security/availability incident.
- **Never overwrite — only union.** Restated because it's the whole point: a single
  set-the-whole-list write that drops a colleague's entry is the failure this methodology
  exists to prevent.
- **Parallelize independent targets.** When the same change applies to N independent
  resources (five firewalls, three config files), each write is slow, and they don't depend
  on each other — fire them **concurrently** and wait, instead of looping serially. Wall-clock
  drops from N×t to ~t. The one constraint: never run two writes against the *same* target at
  once (they conflict) — one job per target.
- **Caches lag.** After re-adding, the consumer may have cached the prior denial for a bit;
  tell the user to restart the thing that was erroring.

## Why a state file beats "just re-add every time"

Without the last-added record, the tool can de-dupe the *current* value but can't recognize
its own *stale* value among a list of opaque entries — so rotated entries accumulate and you
can't safely prune them (you don't know which old IPs were yours vs a teammate's). The state
file is the minimum memory needed to make the operation **converge to exactly one entry that
is mine**, no matter how many times my value rotates.

## Adapting to your stack

- **Allowlist** — firewall IP rules, CORS origins, `authorized_keys`, an API allowlist, a
  "trusted callers" config. Anything that's a *set you contribute one element to* and whose
  write API replaces the whole set.
- **Your value** — the per-machine/per-developer thing: public IP, public key, a callback
  origin. Auto-detect it (e.g. an IP-echo service) and allow an explicit override.
- **State file** — `~/.local/share/<app>/<allowlist>-last-added`. One line: the last value
  this tool wrote.
- **Scope guard** — whatever names "this is the dev environment, not prod": an active cloud
  subscription, a profile name, a context. Assert it before writing.
- **Reset trigger** — the thing that wipes the allowlist (an infra deploy, a config-mgmt run)
  is why the tool must be *re-runnable on demand*; mention it so the user knows when to re-run.
