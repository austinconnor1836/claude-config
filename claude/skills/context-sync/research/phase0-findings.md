# Phase 0 — Custom Connector Feasibility Research

Date researched: 2026-06-12
Researcher: Claude (Opus 4.7, 1M ctx)

## TL;DR (the one question that gates Phase 1)

**Q: Can Austin register a custom remote MCP connector on his current Anthropic
plan (claude.ai Pro / Max)?**

**A: YES.** Custom connectors for remote MCP are available on Free, Pro, Max,
Team, and Enterprise plans. The feature is in beta but shipped. Setup is in
**Customize → Connectors → + → Add custom connector** on claude.ai (web and
mobile). [[support.claude.com — get started]][1]
[[support.claude.com — extend Claude]][2]

**BUT — major scope correction to the brief:**

The brief specifies **shared-secret bearer auth** (an `Authorization: Bearer
<token>` header that the server validates against a 32-byte random token in
`state/auth-token`). **This will not work as a claude.ai custom connector
because claude.ai's connector registration UI does not accept a user-supplied
static bearer token or custom header.** [[GitHub issue #112 — closed "not
planned"]][3]

The only auth shapes the claude.ai connector UI actually accepts are:

1. **No auth** — server is fully open. Acceptable for personal-use on a
   single-machine setup behind a hard-to-guess URL but **publicly reachable**,
   which is a non-starter for the context-sync use case (would leak Claude
   Code session metadata to anyone who finds the URL).
2. **OAuth 2.1 + PKCE** — the spec-mandated path. Requires implementing
   `/.well-known/oauth-protected-resource`, `/authorize`, `/token`, dynamic
   client registration (or the user pasting Client ID + Secret in Advanced
   Settings). [[MCP authorization spec 2025-11-25]][4]
3. **Lazy auth** (a recent addition) — server returns `401` with a
   `WWW-Authenticate` header when a protected tool is called; Claude renders an
   inline **Connect** card; user authenticates in a popup. Underneath, this is
   still OAuth — the popup runs the OAuth flow. [[claude.com — lazy auth]][5]

Tokens-in-URL (`?token=…`) are **explicitly prohibited** by the MCP spec and
rejected by claude.ai. [[GitHub issue #112][3]]

### Recommendation for Phase 1+2

**Replace "shared-secret bearer auth" with a minimal one-user OAuth 2.1
implementation.** The server publishes a Protected Resource Metadata document,
issues a single bound credential set, and only Austin can complete the OAuth
flow. The "shared secret" still exists internally — it's just wrapped in a
token endpoint instead of consumed directly by Claude.

Concretely for a single-user personal server, the simplest defensible shape:

- Implement `/.well-known/oauth-protected-resource` + `/.well-known/oauth-authorization-server`
- Static Client ID baked into the server config (registered in claude.ai
  Advanced Settings)
- Authorization endpoint shows a **single static-password gate** (Austin's
  password — never sent to Claude); on submit, redirects with auth code +
  PKCE-bound state
- Token endpoint exchanges auth code → opaque bearer access token (the
  server's internal trust token — same idea as the original brief, just
  delivered via OAuth)
- Subsequent MCP requests carry `Authorization: Bearer <token>` from Claude;
  server validates and serves
- Token TTL: 24h, refresh supported

**This is more code than a bare bearer scheme but is the only path that
actually lands in a registered claude.ai connector.** Estimate: +2 hours on
Phase 1, no impact to Phase 2 (Tailscale Funnel side is unchanged).

### Alternative path if OAuth is too heavy

The "no-auth + obscure URL" path technically works but is unacceptable for
data containing project state, PR metadata, session titles, etc. Reject.

---

## Q1. Anthropic / claude.ai custom connector — current state

### Transport

**Streamable HTTP is the current standard.** Old HTTP+SSE was deprecated by
the November 2025 MCP spec revision (2025-11-25). Claude.ai's connector
registration accepts Streamable HTTP and falls back to SSE for legacy servers,
but new builds should target **Streamable HTTP only**. [[zylos.ai — MCP
remote evolution]][6] [[apigene.ai — SSE vs Streamable HTTP]][7]

Single endpoint convention: `POST /mcp` and `GET /mcp` (server can
optionally upgrade GET to SSE for streaming responses). FastMCP's
`transport="streamable-http"` runtime does the right thing automatically.

### Auth — what UI actually accepts

The connector form has:

- **MCP Server URL** (required) — must be `https://`, publicly reachable
- **Advanced settings**:
  - **OAuth Client ID** (optional)
  - **OAuth Client Secret** (optional)

There is **no field for a custom header, bearer token, or API key.** This is a
hard limit confirmed by the closed-as-"not planned" issue. Workarounds (e.g.
encoding a token in URL) are explicitly blocked.

### Plan availability

- Free: 1 custom connector
- Pro / Max / Team / Enterprise: more (exact cap not stated, "higher limits")
- Available across web, desktop, and the **mobile apps** (no flag/region
  gating found — feature parity claimed)

### Network requirements

- Server must be reachable from public internet
- If firewalled, allowlist Anthropic's IP ranges (Tailscale Funnel sidesteps
  this — it's a public HTTPS endpoint already, no firewall to configure)

## Q2. MCP Python SDK — current state

- **Package**: `mcp` (pip install `mcp[cli]`)
- **Current stable**: 1.x line (1.27.x as of late May 2026). v2 in alpha — not
  recommended yet. [[pypi.org/project/mcp]][8]
- **FastMCP** is the high-level framework bundled with the SDK (different from
  the standalone `fastmcp` package on GitHub, which is the precursor — use the
  one inside `mcp.server.fastmcp` to stay aligned with the spec).
- **Streamable HTTP** runtime: `mcp.run(transport="streamable-http")`
- **Tools**: `@mcp.tool()` decorator on a typed function; Pydantic/TypedDict/
  dataclass return types are introspected for the schema automatically.

Minimal server skeleton:

```python
from mcp.server.fastmcp import FastMCP

mcp = FastMCP("context-sync", json_response=True)

@mcp.tool()
def whoami() -> dict:
    """Return host/user info."""
    return {"host": "...", ...}

if __name__ == "__main__":
    mcp.run(transport="streamable-http")
```

OAuth integration: the SDK exposes hooks for the authorization endpoints but
does not provide a full OAuth server. For Phase 1 we'll either (a) keep the
server unauth on localhost and defer OAuth to Phase 2 when we expose it, or
(b) wire OAuth in from the start. **Recommendation: defer OAuth to Phase 2**
— Phase 1 only listens on `127.0.0.1`, so auth-on-localhost adds noise without
threat-model value. The auth-token file in the brief becomes the
"introspection secret" the OAuth server validates against in Phase 2.

## Q3. Tailscale Funnel — current state

Funnel is the right answer; the user is already running standalone
`tailscaled` per session memory.

- Allowed funnel ports: **443, 8443, 10000**
- Current command shape:
  ```
  tailscale funnel --https=443 --set-path=/mcp http://127.0.0.1:8770
  ```
  Note: targets must be `http://127.0.0.1:<port>` (loopback only).
- Tear down: append `off` to the same invocation:
  ```
  tailscale funnel --https=443 --set-path=/mcp http://127.0.0.1:8770 off
  ```
- Public URL: stable DNS name tied to the tailnet, e.g.
  `https://austins-macbook-pro-2-2.tailbdd40e.ts.net/mcp` (per session memory,
  this is Austin's tailnet hostname).
- Cert issuance: automatic via Tailscale; no Let's Encrypt setup needed.

## Q4. Mobile vs web differences

No differences found in the docs. The connector list shown in **Settings →
Connectors** on iOS shows the same custom connectors registered on web. Tool
calls executed from a mobile conversation hit the same Anthropic
cloud → MCP server path as web (Anthropic's cloud, not the phone, contacts the
server).

The implication: **the mobile experience the user wants in this brief works
fine on Pro**, no enterprise gate, no mobile-specific blocker.

## Sources

[1]: https://support.claude.com/en/articles/11175166-get-started-with-custom-connectors-using-remote-mcp
[2]: https://support.claude.com/en/articles/11176164-use-connectors-to-extend-claude-s-capabilities
[3]: https://github.com/anthropics/claude-ai-mcp/issues/112
[4]: https://modelcontextprotocol.io/specification/2025-11-25/basic/authorization
[5]: https://claude.com/docs/connectors/building/lazy-authentication
[6]: https://zylos.ai/research/2026-03-08-mcp-remote-evolution-streamable-http-enterprise-adoption
[7]: https://apigene.ai/blog/mcp-streamable-http
[8]: https://pypi.org/project/mcp/

1. [Get started with custom connectors using remote MCP — Claude Help Center][1]
2. [Use connectors to extend Claude's capabilities — Claude Help Center][2]
3. [GitHub anthropics/claude-ai-mcp issue #112 — Bearer token not supported][3]
4. [MCP Specification 2025-11-25 — Authorization][4]
5. [Lazy authentication for MCP servers — claude.com][5]
6. [MCP's Remote Revolution: Streamable HTTP, OAuth, and the Path to 18,000 Servers — Zylos Research][6]
7. [MCP Streamable HTTP Transport: From SSE Migration to Production — Apigene][7]
8. [mcp on PyPI][8]

---

## Final disposition

- **Proceed to Phase 1** with one architecture amendment: Phase 1 stays
  loopback-only + bearer-token (as written in the brief). The auth-token file
  is the **internal trust token**.
- **Phase 2 changes:** the trust token isn't sent to Claude raw. Instead,
  Phase 2 wraps the server in a minimal OAuth 2.1 endpoint set. Claude.ai
  gets an OAuth access token via the standard flow; the server validates that
  token against the internal trust token (or maps it to a derived bearer).
  Tailscale Funnel still does the public-HTTPS-on-port-443 work.
- **Open question deferred to Phase 2**: do we implement a full OAuth server,
  or use a hosted "auth shim" (e.g. Auth0 / Clerk / cloudflare-access-as-an-IdP)?
  Recommend the in-process OAuth implementation — adds ~150 LOC, zero
  dependency on a third party, matches the "this is Austin's personal box"
  spirit. Decide at the Phase 2 gate.
