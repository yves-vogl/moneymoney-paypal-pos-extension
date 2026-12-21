-- src/auth.lua
-- Ownership: AUTH-02 (jwt-bearer grant body), AUTH-04 (cached_token expiry guard),
--            AUTH-05 (no key leakage), AUTH-06 (flat-fallback cache; the
--            "survives EndSession" part retired 2026-12-21, see ADR-0002),
--            D-21 (two-call probe), D-22 (extract client_id from assertion payload),
--            D-23c (nested + flat double-write), D-23d (60s pre-expiry guard),
--            D-25 (transport via M_http), SEC-03 (key safe), ACCT-04 (multi-merchant),
--            ADR-0002 amendment 2026-12 (the cache follows the credential).
-- The M_auth table is predeclared in src/webbanking_header.lua.
-- All functions in this file run inside the do...end block that tools/build.lua
-- wraps around each non-header/non-entry module (see tools/build.lua L164).

-- _b64url_decode(s) -> string|nil (private, scoped to this do...end block)
-- RFC 7515 Appendix C: translate base64url alphabet to standard base64,
-- restore padding to mod-4 boundary, then decode via MM.base64decode.
-- Returns nil when s is not a string.
local function _b64url_decode(s)
  if type(s) ~= "string" then return nil end
  s = s:gsub("-", "+"):gsub("_", "/")
  local pad = (4 - (#s % 4)) % 4
  s = s .. string.rep("=", pad)
  return MM.base64decode(s)
end

-- M_auth._decode_jwt_payload(jwt) -> table|nil
-- Split jwt on '.', verify three segments, base64url-decode the middle segment,
-- JSON-parse inside pcall (input is attacker-controlled per threat T-02-03-01).
-- Returns the decoded payload table, or nil on any structural failure.
-- Never emits log lines; never leaks JWT segments in return values.
function M_auth._decode_jwt_payload(jwt)
  if type(jwt) ~= "string" or #jwt == 0 then return nil end
  local h, p, sig = jwt:match("^([^.]+)%.([^.]+)%.([^.]+)$")
  if not h or not p or not sig then return nil end
  local raw = _b64url_decode(p)
  -- S-05: MM.base64decode may return a non-string truthy value on malformed
  -- input; applying # to a non-string throws. Check type before length.
  if not raw or type(raw) ~= "string" or #raw == 0 then return nil end
  -- pcall is mandatory: the payload is attacker-controlled; JSON() will call
  -- Lua error() on malformed input, which would otherwise abort the chunk.
  local ok, parsed = pcall(function()
    return JSON(raw):dictionary()
  end)
  if not ok or type(parsed) ~= "table" then return nil end
  return parsed
end

-- M_auth._extract_client_id(jwt) -> string|nil
-- Read the client identity from the JWT's own public payload (D-22).
-- MM-C-11 / D-22 (planning decision): the `aud` claim is used only when it is
-- UUID-shaped (Zettle client ids are UUIDs; some API keys carry a non-UUID
-- audience such as "iZettle"). Otherwise a UUID-shaped `client_id` claim wins.
-- If neither claim is UUID-shaped the previous behaviour is kept:
-- aud (string) -> aud[1] (array) -> client_id (string) -> nil.
-- Runs synchronously, zero network calls; a malformed key returns nil so
-- InitializeSession2 (Wave 3) can fail fast with error.invalid_grant.
local function _is_uuid(v)
  return type(v) == "string"
    and v:match("^%x%x%x%x%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%x%x%x%x%x%x%x%x$") ~= nil
end

function M_auth._extract_client_id(jwt)
  local payload = M_auth._decode_jwt_payload(jwt)
  if not payload then return nil end
  local aud = payload.aud
  local aud_s = nil
  if type(aud) == "string" and #aud > 0 then
    aud_s = aud
  elseif type(aud) == "table" and type(aud[1]) == "string" and #aud[1] > 0 then
    aud_s = aud[1]
  end
  local cid = payload.client_id
  if _is_uuid(aud_s) then return aud_s end
  if _is_uuid(cid) then return cid end
  if aud_s then return aud_s end
  if type(cid) == "string" and #cid > 0 then return cid end
  return nil
end

-- _forget_on_rejection(status) — private
-- ADR-0002 amendment 2026-12: 400/401/403 are the statuses M_errors maps to
-- LoginFailed, i.e. the issuer rejected the credential of this bank access.
-- Bearers minted for it earlier are forgotten at that moment instead of
-- staying in LocalStorage until they expire. Network failures, 429 and 5xx
-- say nothing about the credential and leave the cache alone.
local function _forget_on_rejection(status)
  if status == 400 or status == 401 or status == 403 then
    M_auth.invalidate_all()
  end
end

-- M_auth.exchange_assertion(api_key, client_id)
--   -> (token_table|nil, status:integer|nil, raw_body:string)
--
-- POSTs the JWT-bearer assertion grant to oauth.zettle.com/token (AUTH-02 / D-25).
-- The api_key (assertion) is the user-supplied JWT API key; it is forwarded as
-- the assertion form field and NEVER persisted — only the returned access_token
-- enters the cache (AUTH-05 / SEC-03 / T-02-05-01).
-- Transport is fully delegated to M_http.post_form; no log lines emitted here.
-- A rejected grant forgets the cached bearers (see _forget_on_rejection).
function M_auth.exchange_assertion(api_key, client_id)
  local body = {
    grant_type = "urn:ietf:params:oauth:grant-type:jwt-bearer",
    client_id  = client_id,
    assertion  = api_key,
  }
  local parsed, status, raw = M_http.post_form("https://oauth.zettle.com/token", body, {})
  _forget_on_rejection(status)
  return parsed, status, raw
end

-- M_auth.fetch_profile(access_token)
--   -> (profile_table|nil, status:integer|nil, raw_body:string)
--
-- GETs oauth.zettle.com/users/self with Authorization header (D-21 leg 2).
-- Returns {uuid, organizationUuid, publicName, ...} on success.
-- Transport delegated to M_http.get_json; Authorization header never logged
-- (T-02-04-02 / T-02-05-02 — M_http.get_json structurally omits headers from logs).
-- A rejected profile call ends the login in LoginFailed as well and forgets the
-- cached bearers (see _forget_on_rejection).
function M_auth.fetch_profile(access_token)
  local parsed, status, raw = M_http.get_json(
    "https://oauth.zettle.com/users/self",
    { Authorization = "Bearer " .. access_token }
  )
  _forget_on_rejection(status)
  return parsed, status, raw
end

-- _cache_write(orgUuid, entry) — private
-- D-23c double-write: always writes to BOTH the nested LocalStorage.zettle[orgUuid]
-- table AND the flat LocalStorage["zettle:"..orgUuid] JSON-string path.
-- The flat path keeps the entry readable within a session (AUTH-06 / T-02-05-05)
-- when Q5 prevents the nested table from persisting. EndSession removes both
-- representations (ADR-0002, amendment 2026-12-21).
-- ACCT-04: keys by orgUuid, so an entry can never be read for another merchant.
local _FLAT_PREFIX = "zettle:"

local function _cache_write(orgUuid, entry)
  LocalStorage.zettle = LocalStorage.zettle or {}
  LocalStorage.zettle[orgUuid] = entry
  LocalStorage[_FLAT_PREFIX .. orgUuid] = JSON():set(entry):json()
end

-- _cache_drop(orgUuid) — private
-- Removes both representations of one entry. Never creates LocalStorage.zettle.
local function _cache_drop(orgUuid)
  if type(LocalStorage.zettle) == "table" then
    LocalStorage.zettle[orgUuid] = nil
  end
  LocalStorage[_FLAT_PREFIX .. orgUuid] = nil
end

-- _cached_orgs() -> { [orgUuid] = true } — private
-- Every merchant with a cache entry in either representation: a string key of
-- the nested LocalStorage.zettle table or a flat "zettle:<orgUuid>" key (the
-- flat key can be the only one left, see _cache_read). The set is collected
-- first and applied by the caller afterwards, so no LocalStorage field is
-- assigned while the store is being traversed.
local function _cached_orgs()
  local orgs = {}
  if type(LocalStorage) ~= "table" then return orgs end
  if type(LocalStorage.zettle) == "table" then
    for orgUuid in pairs(LocalStorage.zettle) do
      if type(orgUuid) == "string" then orgs[orgUuid] = true end
    end
  end
  for key in pairs(LocalStorage) do
    if type(key) == "string" and #key > #_FLAT_PREFIX
        and key:sub(1, #_FLAT_PREFIX) == _FLAT_PREFIX then
      orgs[key:sub(#_FLAT_PREFIX + 1)] = true
    end
  end
  return orgs
end

-- _cache_read(orgUuid) -> entry_table|nil — private
-- D-23c read priority: nested first; flat-string fallback on miss.
-- pcall-wraps the JSON parse of the flat string (T-02-05-05: flat value may be
-- corrupted or absent; we must not abort the chunk on parse failure).
local function _cache_read(orgUuid)
  -- 1. Nested path (fast path; available in-session)
  if LocalStorage.zettle and LocalStorage.zettle[orgUuid] ~= nil then
    return LocalStorage.zettle[orgUuid]
  end
  -- 2. Flat-string fallback (D-23c / AUTH-06): used when the nested table is gone
  local raw = LocalStorage[_FLAT_PREFIX .. orgUuid]
  if type(raw) == "string" and #raw > 0 then
    local ok, parsed = pcall(function()
      return JSON(raw):dictionary()
    end)
    if ok and type(parsed) == "table" then
      return parsed
    end
  end
  return nil
end

-- M_auth.persist_session(token_table, profile, client_id)
-- Assembles and writes the D-23c cache entry for one merchant session.
-- Cache entry shape (strings + integers only — no function values):
--   { access_token, obtained_at, expires_at, client_id, uuid, publicName }
-- The api_key/assertion is STRUCTURALLY ABSENT from this entry (AUTH-05 / SEC-03 /
-- T-02-05-01). Only the Zettle-issued access_token lives in LocalStorage.
-- publicName may be nil if /users/self did not return it; ListAccounts handles fallback.
-- B-02 / S-01 defensive guard: a nil or empty-string organizationUuid (e.g. from a
-- malformed /users/self 200 response) would cause "table index is nil" in _cache_write.
-- Return nil early so the caller can surface a clean error rather than a Lua crash.
-- ADR-0002 amendment 2026-12: MoneyMoney keeps LocalStorage per bank access and
-- a bank access holds one API key, hence one merchant. An entry of any other
-- merchant was minted from a credential that has since been replaced, so a
-- successful login removes it; its bearer must not be offered to RefreshAccount
-- for the up to two hours it would otherwise remain fresh.
function M_auth.persist_session(token_table, profile, client_id)
  local orgUuid = profile and profile.organizationUuid
  if type(orgUuid) ~= "string" or orgUuid == "" then
    return nil
  end
  local now = os.time()
  local entry = {
    access_token = token_table.access_token,
    obtained_at  = now,
    expires_at   = now + (tonumber(token_table.expires_in) or 7200),
    client_id    = client_id,
    uuid         = profile.uuid,
    publicName   = profile.publicName,
  }
  for other in pairs(_cached_orgs()) do
    if other ~= orgUuid then _cache_drop(other) end
  end
  _cache_write(orgUuid, entry)
  return nil
end

-- M_auth.has_other_merchant(orgUuid) -> boolean
-- True when the cache holds an entry of a different merchant and none for
-- orgUuid: the stored API key now belongs to another merchant (persist_session
-- keeps only the entry of the current key). Read-only; creates nothing.
function M_auth.has_other_merchant(orgUuid)
  local orgs = _cached_orgs()
  if orgs[orgUuid] then return false end
  return next(orgs) ~= nil
end

-- M_auth.invalidate(orgUuid)
-- Removes the cache entry of one merchant, nested and flat (ADR-0002 amendment
-- 2026-12). Called when a resource endpoint answered 401 for its bearer
-- (ADR-0005 Invariant 4): the bearer is neither offered again by cached_token
-- nor left in LocalStorage. No re-mint; the next InitializeSession2 writes a
-- complete entry again. Unknown merchants and non-string arguments are ignored
-- and create nothing. Emits no log line.
function M_auth.invalidate(orgUuid)
  if type(orgUuid) ~= "string" or orgUuid == "" then return nil end
  _cache_drop(orgUuid)
  return nil
end

-- M_auth.invalidate_all()
-- Removes the cache entry of every merchant. Called when the issuer rejects
-- the credential of this bank access (see _forget_on_rejection).
function M_auth.invalidate_all()
  for orgUuid in pairs(_cached_orgs()) do
    _cache_drop(orgUuid)
  end
  return nil
end

-- M_auth.cached_token(orgUuid) -> string|nil
-- Returns the cached access_token when fresh, nil otherwise (D-23d).
-- Pre-expiry guard: returns nil when now >= expires_at - 60, giving caller
-- 60 seconds to complete in-flight requests before the token actually expires
-- (T-02-05-04). Emits one info log line on expiry for forensic tracing
-- (only orgUuid prefix, never the token — T-02-05-02).
function M_auth.cached_token(orgUuid)
  local entry = _cache_read(orgUuid)
  if not entry or not entry.access_token then return nil end
  local now = os.time()
  if now >= (entry.expires_at or 0) - 60 then
    M_log.info("cached_token: expired for org=" .. tostring(orgUuid):sub(1, 8))
    return nil
  end
  return entry.access_token
end
