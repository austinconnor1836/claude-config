# Methodology: local multi-service stack lifecycle

> The transferable pattern behind a `start-app` / `stop-app` / `check-app` skill trio:
> bring up N background services + a UI, with accessible logs, idempotent start/stop,
> a health probe, and a port registry so several stacks can coexist.

## The problem it solves

Real apps are rarely one process. A working local environment is a *cluster*: several
backend services, a frontend dev server, and the wiring that lets them find each other.
Driving that by hand — remembering each launch command, where each log goes, which port
each binds, and how to tear it all back down — is error-prone and unrepeatable. Two
failure modes dominate:

1. **Orphaned / half-up state.** You start the stack, something was already running, ports
   collide, and now you have two half-broken copies and no clean way back.
2. **Silent stomping.** A second terminal (or a second agent) starts "the stack" and
   silently tears down the one the first was using, because the services bind *fixed*
   ports and resolve each other by *fixed* identifiers — only one set can exist at a time.

The fix is to treat the stack as a managed resource with three verbs — **start**, **stop**,
**status** — each idempotent, each logging to a known place, and an explicit **registry**
that records who owns the shared, single-instance parts.

## The three verbs

Model the stack as a tiny lifecycle API. Each verb is a separate skill/command so the agent
(or a human) can compose them.

| Verb | Contract |
|---|---|
| **start** | Idempotent. Stop any stale copy first, then launch every service **in the background with a known log path**, then report what came up and where the logs are. Re-running it converges to "up," never to "two copies." |
| **stop** | Idempotent. Tear down whatever is up; report "nothing was running" rather than erroring when it's already down. Supports a *full* stop and a *scoped* stop (one instance only). |
| **status** | Read-only. Probe each half independently and report **up / down / partial**, naming exactly what's missing. Recommends the next verb. Never mutates. |

### start — idempotent, background, logged

The start procedure is always: **stop-stale → launch-each-in-background → report**.

- **Stop-stale first.** Begin by stopping any existing instance of the parts you're about
  to (re)launch. This is what makes start idempotent — running it twice converges instead
  of doubling up.
- **Background with a captured log.** Every long-running process launches detached, with its
  stdout/stderr teed to a **predictable, documented path** (e.g. `/tmp/<app>-<service>.log`).
  The whole point of "accessible logs" is that the next step — debugging — never has to ask
  "where did that process's output go?" Use the harness's background-task facility (don't
  rely on a bare `&` that dies with the shell).
- **Report, don't narrate.** End by printing: which services started, their URLs/ports, and
  every log path. A reader should be able to start debugging from the report alone.

### stop — idempotent, scoped or full

- **Full stop:** tear down every service + every UI instance, and **clear the registry** so
  the machine is provably clean.
- **Scoped stop:** tear down only *one* instance (e.g. one feature-branch's UI on its own
  port) and release only its registry entry — leaving a parallel instance untouched. Stop
  the shared, single-instance backend **only if this instance currently owns it**.
- Treat "already stopped" as success. `... || true` on each teardown; report "nothing was
  running" instead of failing.

### status — read-only, three-state

Probe each half of the stack with an independent signal and classify:

- **Fully up** — every expected service process present, every expected port bound.
- **Fully down** — no processes, no bound ports.
- **Partial** — anything in between (backend up but UI down, only some service ports bound,
  fewer services than expected). Name precisely what's missing.

Useful probe signals, run in parallel:

- a process/orchestrator listing (`<orchestrator> list`, `pgrep`, etc.),
- a port-binding check on each expected port (`lsof -nP -iTCP:<port> -sTCP:LISTEN`),
- optionally an HTTP health endpoint.

Then recommend the next verb: down → *start*; partial → *stop* then *start* (the fastest
path back to a known-good state).

## The port registry: making the single-stack constraint explicit

The hardest part is **parallelism**. Often the backend is *single-stack*: its services bind
fixed ports and discover each other by fixed identifiers, so only one backend can exist on
the machine at a time. But the **UI is cheap to duplicate** — it's just a dev server you can
bind to a different port and point at the one shared backend.

A small machine-local **registry file** (a JSON under a state dir) turns this implicit
constraint into an enforced one:

- **Backend lock.** Records which instance (story/branch/feature key) owns the live backend.
  `claim-backend <key>` succeeds only if no other key holds it; it **refuses to stomp** a
  foreign live stack and exits non-zero with a message. An explicit `--takeover` is the only
  way past — and the agent must never pass it on the user's behalf without being asked,
  because takeover kills the other instance's backend.
- **UI slots.** `ui-slot <key>` hands each instance its own UI port from a stepped series
  (3000, 3010, 3020, …) and remembers the allocation, so a second instance runs its UI on a
  fresh port that proxies to the one shared backend instead of colliding.
- **Release.** `stop` releases the claiming key's entries; a full stop clears the file.

This is the core insight: **separate the resources that are genuinely single-instance from
the ones that are cheap to parallelize, and let a registry arbitrate only the scarce ones.**
The shared backend is gated by a lock; the UI is multiplexed by slot. The result is "as much
parallelism as the architecture safely allows, and no more."

### Why a registry beats ad-hoc port-guessing

- It's the *source of truth* for "who owns the backend right now" — so a teardown can be
  surgical (kill only my UI's port) instead of a blunt `pkill 'next dev'` that murders a
  teammate's parallel instance.
- A stepped slot series avoids collisions without per-instance config.
- It survives across shells and agents (it's a file, not shell state).

## Idempotency, stated as invariants

- **start ∘ start = start.** Running start twice equals running it once (stop-stale guard).
- **stop ∘ stop = stop.** Running stop when nothing is up is a no-op that reports success.
- **status is pure.** It never changes state; it's safe to run any number of times.
- **Scoped teardown is surgical.** Stopping instance A never disturbs instance B — kill by
  *that instance's* port, not by process-name pattern.

## Adapting to your stack

The pattern is invariant; map these slots to your reality:

- **Orchestrator** — whatever launches your services (a process manager, `docker compose`,
  `foreman`/`overmind`, a service-mesh launcher, raw background processes). The "stop-stale"
  and "list" verbs call into it.
- **Fixed-port set** — the ports your single-stack backend binds. Enumerate them; the health
  probe and the lock-liveness check read them.
- **UI dev server** — the cheap-to-duplicate process. It takes a `PORT` and (usually) a
  proxy flag that points it at the shared backend.
- **State dir** — where the registry JSON and any toggle/marker files live (e.g.
  `~/.local/share/<app>/` or `~/.claude/`).
- **Worktree/instance key** — whatever distinguishes parallel instances (a branch name, a
  ticket id, "main"). It's the registry's primary key and the UI-slot key.

If your backend is *not* single-stack (every service can bind a per-instance port), you may
not need the lock at all — just slots for everything. The registry then degrades to a pure
slot allocator. Keep the three idempotent verbs regardless; they're the durable part.
