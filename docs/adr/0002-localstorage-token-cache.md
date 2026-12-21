# ADR-0002: LocalStorage-backed token cache for the OAuth bearer

## Status

ACCEPTED. Parts of the Decision no longer describe the code; see
"Amendment 2026-12 (review #114)", "Amendment 2026-12 (cache lifecycle)" and
"Amendment 2026-12-21 (EndSession clears the cache)" at the end.

## Date

2026-06-22

## Deciders

Yves Vogl

## Context

Zettle's OAuth `jwt-bearer` assertion-grant flow returns a `Bearer` access
token with `expires_in: 7200` (two hours) and **no refresh token**. To stay
under that two-hour window, the extension must mint a new token by replaying
the same `assertion` (the user-provided API key) against
`https://oauth.zettle.com/token` whenever the cached token is missing or
nearly expired.

Re-minting on every single `RefreshAccount` invocation would:

- Add ~200 ms per refresh (HTTPS round-trip + OAuth handshake) for no
  cross-refresh value — the token is valid for two hours.
- Burn Zettle's `/token` rate budget unnecessarily — Zettle does not document
  per-merchant token-endpoint quotas precisely, and `MoneyMoney` users often
  trigger an account refresh manually multiple times per minute when
  reconciling.
- Make the user-visible failure mode of a revoked API key indistinguishable
  from a transient network failure (every refresh attempts a fresh mint).

Phase 1 Q5 (`docs/adr/0003-sandbox-probe-results.md`) confirmed MoneyMoney's
`LocalStorage` global table is available, is per-account, and survives
MoneyMoney restarts and quit/relaunch cycles. It is therefore the natural
cache substrate.

This ADR retroactively documents the Phase-2 decision (Plan 02-05; commits
landed 2026-06-16..18) so a future maintainer can read the cache schema and
invalidation rules in one place without reading the source end-to-end.

References:

- Phase-1 ADR-0003 Q5 — LocalStorage availability + per-account scope.
- Phase-2 Plan 02-05 — token cache implementation in `src/auth.lua`.
- Phase-5 ADR-0005 §ERR-04 — token-revoked recovery layered on this cache.
- CLAUDE.md "Token TTL = 7200 s; re-request when ≤60 s remain."

## Decision

Cache the access token plus its provenance in `LocalStorage.zettle`, with the
following schema:

```lua
LocalStorage.zettle = {
  access_token = "<opaque-bearer-string>",   -- as returned by /token
  obtained_at  = <integer-epoch-seconds>,    -- os.time() at mint
  expires_at   = <integer-epoch-seconds>,    -- obtained_at + expires_in
  client_id    = "<jwt-claims-client_id>",   -- decoded from the assertion JWT
}
```

`M_auth.cached_token()` returns the cached `access_token` when
`os.time() < expires_at - 60` (60-second safety margin against clock skew and
TTL expiration during an in-flight request) AND the `client_id` field matches the freshly
decoded assertion's `client_id` claim. Mismatch (the user pasted a different
API key into MoneyMoney's credentials dialog) discards the cache and re-mints.

When `cached_token()` returns `nil`, `M_auth.mint_token()` calls
`oauth.zettle.com/token`, on success writes the full record back to
`LocalStorage.zettle`, and returns the new bearer.

The `client_id` field is reserved for ADR-0006's Phase-7 forward-compat:
once a second auth flow (OAuth Authorization-Code grant) is added, a single
MoneyMoney instance may hold tokens for multiple clients; the field
distinguishes them. For v1.0.x (assertion-grant-only) the field is recorded
but never used to choose between code paths — the freshness check alone is
sufficient.

> **Note (P6-R-13):** ADR-0002 and ADR-0006 were authored in the same
> Phase-6 batch (commits landed 2026-06-22). The cross-reference here
> to "ADR-0006's Phase-7 forward-compat" is a forward declaration —
> ADR-0006 was not in `main` at the time ADR-0002 was first sketched;
> both ADRs landed together to ensure the forward-compat semantics
> stayed consistent across the pair.

## Consequences

**Positive:**

- Cross-`RefreshAccount` reuse — typical merchant runs 1–4 refreshes per
  business day, all served from cache.
- Cross-MoneyMoney-restart preservation — `LocalStorage` is persisted by
  MoneyMoney; a quit/relaunch the same morning still has a valid token.
- First-refresh-after-restart latency drops from ~250 ms to ~90 ms.
- Foundation for ERR-04 (token-revoked recovery): when a 401 surfaces
  mid-refresh, the layer above invalidates the cache, re-mints once, and
  retries — preserving the user's session.

**Negative:**

- A copy of the bearer token lives on disk inside MoneyMoney's encrypted
  database. The window of exposure is 7200 seconds. Mitigations:
  - The user-provided **API key** (the assertion JWT) is the durable
    credential and is NEVER cached — only the short-lived bearer is.
  - MoneyMoney encrypts its database at rest using the user's macOS
    Keychain-protected password.
  - The SEC-01 redactor strips `Bearer` and JWT shape from logs so the
    token never escapes via `M_log` (see `src/log.lua` D-79 sentinel).

**Schema migration constraint:**

- The schema is **frozen for v1.0.x**. Any future change (e.g. adding a
  `refresh_token` field for ADR-0006's Phase-7 OAuth-Code flow) MUST be
  read-compatible: a v1.0.x cache must be readable by the new code, with
  missing fields treated as cache-miss rather than parse-error. No
  migration is planned for v1.0.x.

## References

- `src/auth.lua` — `M_auth.cached_token()`, `M_auth.mint_token()`,
  `LocalStorage.zettle` writes.
- Phase-2 RESEARCH §JWT decoder (`spec/fixtures/auth/`) — JWT-shape test
  fixtures used to validate the `client_id` extraction.
- Phase-1 ADR-0003 Q5 — `LocalStorage` availability finding.
- Phase-5 ADR-0005 §ERR-04 — token-revoked recovery layered on this cache.
- CLAUDE.md — "Token TTL = 7200 s; re-request when ≤60 s remain."

## Amendment 2026-12 (review #114)

Review #114 (finding MM-C-10) compared this ADR with `src/auth.lua` and
`src/entry.lua`. Parts of the Decision and Consequences sections describe
behaviour that was never implemented. Where the text above differs, the
following describes what the code does.

- **Schema.** The entry is stored per merchant:
  `LocalStorage.zettle[<organizationUuid>] = { access_token, obtained_at,
  expires_at, client_id, uuid, publicName }`, plus the same entry as a JSON
  string under `LocalStorage["zettle:" .. <organizationUuid>]`, which is read
  as a fallback when the nested table is absent. `expires_at` is
  `obtained_at + expires_in`, or `obtained_at + 7200` when `expires_in` is
  missing.
- **Reads.** `M_auth.cached_token(orgUuid)` returns the token unless
  `os.time() >= expires_at - 60`. There is no `client_id` comparison:
  `client_id` is written and never read, so nothing discards the cache on a
  mismatch. A different API key is handled by `InitializeSession2`, which
  always mints a fresh token and overwrites the entry of the merchant it
  belongs to.
- **No `M_auth.mint_token()` and no re-mint on expiry.** Minting happens only
  in `InitializeSession2` (token request, `/users/self`, `persist_session`),
  and `InitializeSession2` never consults the cache. `RefreshAccount` only
  reads it: when `cached_token` returns nil (missing or expired) it returns
  `error.session_expired` ("Sitzung abgelaufen — bitte den Abruf erneut
  starten."; before #118 it returned "Netzwerkfehler: —"); the message asks
  for a new run, which goes through `InitializeSession2` and mints a fresh
  token. A 401 from a resource endpoint returns
  `error.token_revoked` (ADR-0005, Invariant 4); the cache is neither
  invalidated nor retried. The "invalidates the cache, re-mints once, and
  retries" bullet under Positive consequences was never implemented and
  contradicts ADR-0005 Invariant 4.
- **`EndSession` does not clear the cache.** It closes the HTTP connection
  only; the entry stays in `LocalStorage` until the next `InitializeSession2`
  overwrites it or the token expires.
- **Persistence.** The Context says ADR-0003 Q5 confirmed that `LocalStorage`
  survives restarts. Q5 confirmed only that it is writable; cross-restart
  persistence was not observed. MoneyMoney's API documentation states that
  the store is kept per bank access and saved after the script has run
  (checked 2026-12-11).
- **Unverified figures.** The latency figures (~200 ms, ~250 ms to ~90 ms)
  have no measurement in the repository, and MoneyMoney's WebBanking
  documentation does not describe how it protects `LocalStorage` on disk;
  the sentence about Keychain-protected encryption is therefore unconfirmed.
  The short token lifetime is the only mitigation this ADR can rely on.
- **References.** `CLAUDE.md` was removed from the repository (#41). The
  7200-second lifetime and the absence of a refresh token for this grant are
  documented in Zettle's authorization guide (checked 2026-12-11).

## Amendment 2026-12 (cache lifecycle)

Dated 2026-12-15, follow-up to review #114. It supersedes two statements of
the amendment above: "nothing discards the cache on a mismatch" and "the
cache is neither invalidated nor retried". Everything else there stands.

MoneyMoney keeps `LocalStorage` per bank access ("Der Speicher ist je
Bankzugang getrennt", WebBanking API reference, checked 2026-12-15), and a
bank access holds one API key, hence one merchant. The cache now follows
that credential.

- **Login for another merchant.** `M_auth.persist_session` removes the nested
  and the flat entry of every other merchant before it writes the entry of
  the merchant the current API key belongs to. Before this change, replacing
  the API key with the key of another merchant left the previous merchant's
  entry in place. `RefreshAccount` for the existing account then used that
  bearer, minted from the replaced key, until it expired (up to two hours),
  and `ListAccounts` kept listing the previous merchant.
- **Login rejected.** When `/token` or `/users/self` answers with a status
  that `M_errors` maps to `LoginFailed` (400, 401, 403),
  `M_auth.invalidate_all` removes every cached entry. Network failures, 429
  and 5xx say nothing about the credential and leave the cache alone.
- **401 from a resource endpoint.** `RefreshAccount` calls
  `M_auth.invalidate(orgUuid)` when a fetch returns `error.token_revoked`.
  There is still no re-mint and no retry (ADR-0005, Invariant 4).
- **What invalidation removes.** The whole entry of the merchant, nested and
  flat, including `publicName`. No partial entries are written, so the schema
  is unchanged. The next successful `InitializeSession2` writes a complete
  entry again; `ListAccounts` runs only after it (WebBanking API reference,
  "Bankzugang einrichten").
- **Unchanged.** `InitializeSession2` mints on every call and never reads the
  cache, so the cache saves no token request; it only carries the bearer from
  `InitializeSession2` to `RefreshAccount`. `EndSession` leaves the entry in
  place: after a successful refresh the bearer stays in `LocalStorage` until
  the next login replaces it or it expires.
- **Not handled.** The WebBanking API has no callback for a deleted account
  or bank access, so the extension cannot remove the entry at that moment.
  `os.time()` moving backwards makes an entry look fresh for longer than it
  is; Zettle then answers 401 and the entry is removed as described above.
  In both cases the limit is the bearer's own lifetime at Zettle.
- **Unverified.** Removing leftover flat entries relies on
  `pairs(LocalStorage)` returning the stored keys. The API reference describes
  `LocalStorage` as a Lua table; the behaviour was not observed in MoneyMoney
  itself. Leftovers that also exist in the nested table are found either way.

## Amendment 2026-12-21 (EndSession clears the cache)

The maintainer decided on 2026-12-21, following the recommendation in the
review in #114, that `EndSession` removes the cached token.

- **Decision.** `EndSession` calls `M_auth.invalidate_all()` before
  `M_http.shutdown()`, so the token is gone even if closing the connection
  fails. `invalidate_all` removes every merchant entry, nested
  (`LocalStorage.zettle[org]`) and flat (`"zettle:<org>"`). `update_check` and
  all other `LocalStorage` keys stay. The flat-key read fallback in
  `_cache_read` is unchanged.
- **Reason.** Nothing reads the token after the session: `InitializeSession2`
  mints a new one on every login and never consults the cache, and
  `RefreshAccount` and `ListAccounts` run inside the session, between login
  and `EndSession` (WebBanking API reference, "Ablauf", checked 2026-12-21:
  "Bankzugang einrichten" is `InitializeSession`, `ListAccounts`, then
  `RefreshAccount` per account, then `EndSession`; "Kontenrundruf" is
  `InitializeSession`, `RefreshAccount` per account, then `EndSession`).
  Until now the bearer stayed at rest in `LocalStorage` for up to two hours
  after the last use, with no benefit.
- **No additional requests.** The cache never saved a token request, and
  clearing it adds none. Zettle's rate limits are unaffected, however many
  accounts refresh.
- **Supersedes.** The bullet "`EndSession` does not clear the cache" in
  "Amendment 2026-12 (review #114)", and the statement "`EndSession` leaves
  the entry in place" under "Unchanged" in "Amendment 2026-12 (cache
  lifecycle)". Requirement AUTH-06 (the token cache survives a MoneyMoney
  restart) is retired.
- **Limits.** If MoneyMoney ends a run without calling `EndSession`, for
  example after an aborted run, the entry stays until the next login replaces
  it or it expires, exactly as before. Whether MoneyMoney always calls
  `EndSession` was not observed in MoneyMoney itself; the statement rests on
  the API reference.
