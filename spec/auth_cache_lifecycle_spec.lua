-- spec/auth_cache_lifecycle_spec.lua
-- Lifecycle edges of the LocalStorage token cache (ADR-0002, "Amendment
-- 2026-12 (cache lifecycle)", review #114).
--
-- MoneyMoney keeps LocalStorage per bank access and a bank access holds one
-- API key, hence one merchant. The cache therefore has to follow the
-- credential:
--   * a successful login leaves only the entry of the merchant the current
--     API key belongs to;
--   * a login the issuer rejects removes every cached entry;
--   * a resource endpoint that answers 401 removes the entry of the bearer
--     it rejected.
-- Failures that say nothing about the credential (network, 429, 5xx) leave
-- the cache alone.

-- luacheck: ignore 631

local Mocks    = require("spec.helpers.mm_mocks")
local Fixtures = require("spec.helpers.fixtures")

-- Build a fresh artifact once before the suite.
do
  local ok, _, code = os.execute("lua tools/build.lua 2>/dev/null")
  if not ok or code ~= 0 then
    error("auth_cache_lifecycle_spec: failed to build dist/paypal-pos.lua before suite")
  end
end

-- Payload {"aud":"client-x"}; same literal as spec/entry_spec.lua VALID_JWT.
local VALID_JWT = "hdr.eyJhdWQiOiJjbGllbnQteCJ9.sig"

-- organizationUuid of spec/fixtures/auth/users_self_ok.json.
local ORG_A = "b2c3d4e5-f6a7-8901-bcde-f12345678901"
local ORG_B = "c3d4e5f6-a7b8-9012-cdef-123456789012"

-- Bearer placeholders are not JWT-shaped (no two dots), so the SEC-03 walks
-- in other specs never mistake them for an API key.
local TOKEN_OLD = "AT-OLD-KEY"
local TOKEN_NEW = "AT-NEW-KEY"

describe("token cache lifecycle (ADR-0002 amendment 2026-12)", function()

  before_each(function()
    Mocks.setup()
    _G.MM.sleep = function(_) end  -- retry-bearing cases must not block
    dofile("dist/paypal-pos.lua")
  end)

  after_each(function()
    Mocks.teardown()
  end)

  local function token_body(access_token)
    return '{"access_token":"' .. access_token .. '","expires_in":7200,"token_type":"Bearer"}'
  end

  local function profile_body(orgUuid, publicName)
    return '{"uuid":"u-' .. orgUuid:sub(1, 4) .. '","organizationUuid":"' .. orgUuid
      .. '","publicName":"' .. publicName .. '"}'
  end

  -- Runs a complete, successful InitializeSession2 for one merchant.
  local function login(access_token, orgUuid, publicName)
    Mocks.push_response({ content = token_body(access_token) })
    Mocks.push_response({ content = profile_body(orgUuid, publicName) })
    return InitializeSession2(ProtocolWebBanking, "PayPal POS", 1, { { value = VALID_JWT } }, false)
  end

  -- Writes one entry the way M_auth.persist_session stores it (nested + flat)
  -- without going through persist_session itself.
  local function seed(orgUuid, access_token)
    local entry = {
      access_token = access_token,
      obtained_at  = os.time(),
      expires_at   = os.time() + 7200,
      client_id    = "client-x",
      uuid         = "u-1",
      publicName   = "Beispiel Caf\195\169",
    }
    LocalStorage.zettle = LocalStorage.zettle or {}
    LocalStorage.zettle[orgUuid] = entry
    LocalStorage["zettle:" .. orgUuid] = JSON():set(entry):json()
  end

  local function account(orgUuid)
    return { accountNumber = orgUuid, currency = "EUR", balance = 0 }
  end

  -- True when the literal occurs anywhere in LocalStorage (keys or values).
  local function storage_contains(needle)
    local function walk(v)
      if type(v) == "string" then return v:find(needle, 1, true) ~= nil end
      if type(v) ~= "table" then return false end
      for k, child in pairs(v) do
        if walk(k) or walk(child) then return true end
      end
      return false
    end
    return walk(LocalStorage)
  end

  -- -------------------------------------------------------------------------
  -- Credential replaced by the API key of another merchant
  -- -------------------------------------------------------------------------
  describe("login for a different merchant", function()

    it("persist_session drops the nested and flat entry of every other merchant", function()
      seed("org-old", TOKEN_OLD)

      M_auth.persist_session(
        { access_token = TOKEN_NEW, expires_in = 7200 },
        { uuid = "user-2", organizationUuid = "org-new", publicName = "Merchant B" },
        "client-b"
      )

      assert.is_nil(M_auth.cached_token("org-old"),
        "a bearer minted from the replaced credential must not be offered")
      assert.is_nil(LocalStorage.zettle["org-old"])
      assert.is_nil(LocalStorage["zettle:org-old"])
      assert.is_false(storage_contains(TOKEN_OLD),
        "the old bearer must not remain anywhere in LocalStorage")
      assert.equals(TOKEN_NEW, M_auth.cached_token("org-new"))
      assert.is_string(LocalStorage["zettle:org-new"])
    end)

    it("persist_session drops a leftover that exists only as a flat entry", function()
      -- ADR-0003 Q5 worst case: the nested table did not survive a restart.
      seed("org-old", TOKEN_OLD)
      LocalStorage.zettle = nil

      M_auth.persist_session(
        { access_token = TOKEN_NEW, expires_in = 7200 },
        { uuid = "user-2", organizationUuid = "org-new", publicName = "Merchant B" },
        "client-b"
      )

      assert.is_nil(LocalStorage["zettle:org-old"])
      assert.is_nil(M_auth.cached_token("org-old"))
      assert.is_false(storage_contains(TOKEN_OLD))
      assert.equals(TOKEN_NEW, M_auth.cached_token("org-new"))
    end)

    it("persist_session leaves LocalStorage keys outside the cache untouched", function()
      seed("org-old", TOKEN_OLD)
      local update_check = LocalStorage.update_check
      LocalStorage.zettlement = "not a cache key"

      M_auth.persist_session(
        { access_token = TOKEN_NEW, expires_in = 7200 },
        { uuid = "user-2", organizationUuid = "org-new", publicName = "Merchant B" },
        "client-b"
      )

      assert.is_table(update_check)
      assert.equals(update_check, LocalStorage.update_check)
      assert.equals("not a cache key", LocalStorage.zettlement)
    end)

    it("RefreshAccount for the previous merchant no longer uses the old bearer", function()
      assert.is_nil(login(TOKEN_OLD, ORG_A, "Haendler A"))
      assert.equals(TOKEN_OLD, M_auth.cached_token(ORG_A))

      -- The user replaces the API key; the new key belongs to another merchant.
      assert.is_nil(login(TOKEN_NEW, ORG_B, "Haendler B"))

      local requests_before = #Mocks._captured_requests
      local result = RefreshAccount(account(ORG_A), 0)

      assert.equals(M_i18n.t("error.other_merchant"), result)
      assert.equals(requests_before, #Mocks._captured_requests,
        "no request may be sent with a bearer of the replaced credential")
      assert.is_false(storage_contains(TOKEN_OLD))
      assert.equals(TOKEN_NEW, M_auth.cached_token(ORG_B))
    end)

    it("ListAccounts lists only the merchant of the current credential", function()
      login(TOKEN_OLD, ORG_A, "Haendler A")
      login(TOKEN_NEW, ORG_B, "Haendler B")

      local accounts = ListAccounts({})

      assert.equals(1, #accounts)
      assert.equals(ORG_B, accounts[1].accountNumber)
    end)

    it("a new login for the same merchant replaces the bearer in place", function()
      login(TOKEN_OLD, ORG_A, "Haendler A")
      login(TOKEN_NEW, ORG_A, "Haendler A")

      assert.equals(TOKEN_NEW, M_auth.cached_token(ORG_A))
      assert.is_false(storage_contains(TOKEN_OLD))
    end)
  end)

  -- -------------------------------------------------------------------------
  -- Credential rejected by the issuer
  -- -------------------------------------------------------------------------
  describe("login rejected by the issuer", function()

    it("invalid_grant on /token forgets the cached bearer", function()
      seed(ORG_A, TOKEN_OLD)
      Mocks.push_response({ content = Fixtures.load("auth/token_invalid_grant") })

      local result = InitializeSession2(ProtocolWebBanking, "PayPal POS", 1,
                                        { { value = VALID_JWT } }, false)

      assert.equals(LoginFailed, result)
      assert.is_nil(M_auth.cached_token(ORG_A))
      assert.is_false(storage_contains(TOKEN_OLD))
    end)

    it("a rejected /users/self call forgets the cached bearer", function()
      seed(ORG_A, TOKEN_OLD)
      Mocks.push_response({ content = token_body(TOKEN_NEW) })
      Mocks.push_response({ content = Fixtures.load("auth/users_self_unauthorized") })

      local result = InitializeSession2(ProtocolWebBanking, "PayPal POS", 1,
                                        { { value = VALID_JWT } }, false)

      assert.equals(LoginFailed, result)
      assert.is_nil(M_auth.cached_token(ORG_A))
      assert.is_false(storage_contains(TOKEN_OLD))
      assert.is_false(storage_contains(TOKEN_NEW),
        "a bearer whose login did not complete must never be stored")
    end)

    it("a rejected login removes the nested and the flat entry", function()
      seed(ORG_A, TOKEN_OLD)
      Mocks.push_response({ content = Fixtures.load("auth/token_invalid_grant") })

      InitializeSession2(ProtocolWebBanking, "PayPal POS", 1, { { value = VALID_JWT } }, false)

      assert.is_nil(LocalStorage.zettle[ORG_A])
      assert.is_nil(LocalStorage["zettle:" .. ORG_A])
    end)

    it("a rejected login on an empty cache creates no cache entry", function()
      Mocks.push_response({ content = Fixtures.load("auth/token_invalid_grant") })

      InitializeSession2(ProtocolWebBanking, "PayPal POS", 1, { { value = VALID_JWT } }, false)

      assert.is_nil(LocalStorage.zettle)
    end)

    it("a network failure on /token keeps the cached bearer", function()
      seed(ORG_A, TOKEN_OLD)
      for _ = 1, 3 do Mocks.push_response({ content = "" }) end

      local result = InitializeSession2(ProtocolWebBanking, "PayPal POS", 1,
                                        { { value = VALID_JWT } }, false)

      assert.is_string(result)
      assert.are_not.equal(LoginFailed, result)
      assert.equals(TOKEN_OLD, M_auth.cached_token(ORG_A),
        "a transport failure says nothing about the credential")
    end)

    it("a rate-limited /token call keeps the cached bearer", function()
      seed(ORG_A, TOKEN_OLD)
      Mocks.push_response({ content = Fixtures.load("auth/token_rate_limited") })
      Mocks.push_response({ content = Fixtures.load("auth/token_rate_limited") })

      local result = InitializeSession2(ProtocolWebBanking, "PayPal POS", 1,
                                        { { value = VALID_JWT } }, false)

      assert.equals(M_i18n.t("error.rate_limit"), result)
      assert.equals(TOKEN_OLD, M_auth.cached_token(ORG_A))
    end)
  end)

  -- -------------------------------------------------------------------------
  -- Bearer rejected by a resource endpoint (ADR-0005 Invariant 4)
  -- -------------------------------------------------------------------------
  describe("401 from a resource endpoint", function()

    local function queue_ok_purchases()
      Mocks.push_response({ content = Fixtures.load("purchases/purchase_simple_sale") })
    end

    it("on the purchases call removes the nested and the flat entry", function()
      seed(ORG_A, TOKEN_OLD)
      Mocks.push_response({ content = Fixtures.load("auth/users_self_unauthorized") })

      local result = RefreshAccount(account(ORG_A), 0)

      assert.equals(M_i18n.t("error.token_revoked"), result)
      assert.is_nil(M_auth.cached_token(ORG_A))
      assert.is_nil(LocalStorage.zettle[ORG_A])
      assert.is_nil(LocalStorage["zettle:" .. ORG_A])
      assert.is_false(storage_contains(TOKEN_OLD))
    end)

    it("a login after the 401 makes the account refreshable again", function()
      seed(ORG_A, TOKEN_OLD)
      Mocks.push_response({ content = Fixtures.load("auth/users_self_unauthorized") })
      RefreshAccount(account(ORG_A), 0)

      assert.is_nil(login(TOKEN_NEW, ORG_A, "Haendler A"))
      queue_ok_purchases()
      Mocks.push_response({ content = Fixtures.load("finance/finance_balance_liquid") })
      Mocks.push_response({ content = Fixtures.load("finance/finance_balance_preliminary") })
      Mocks.push_response({ content = Fixtures.load("finance/finance_empty") })
      local result = RefreshAccount(account(ORG_A), 0)

      assert.is_table(result)
      assert.equals(1, #result.transactions)
      assert.equals("Bearer " .. TOKEN_NEW, Mocks._last_request.headers.Authorization)
    end)

    it("on the balance call forgets the bearer", function()
      seed(ORG_A, TOKEN_OLD)
      queue_ok_purchases()
      Mocks.push_response({ content = '{"error":"invalid_token"}' })

      local result = RefreshAccount(account(ORG_A), 0)

      assert.equals(M_i18n.t("error.token_revoked"), result)
      assert.is_nil(M_auth.cached_token(ORG_A))
      assert.is_false(storage_contains(TOKEN_OLD))
    end)

    it("on the finance transactions call forgets the bearer", function()
      seed(ORG_A, TOKEN_OLD)
      queue_ok_purchases()
      Mocks.push_response({ content = Fixtures.load("finance/finance_balance_liquid") })
      Mocks.push_response({ content = Fixtures.load("finance/finance_balance_preliminary") })
      Mocks.push_response({ content = '{"error":"unauthorized"}' })

      local result = RefreshAccount(account(ORG_A), 0)

      assert.equals(M_i18n.t("error.token_revoked"), result)
      assert.is_nil(M_auth.cached_token(ORG_A))
      assert.is_false(storage_contains(TOKEN_OLD))
    end)

    it("a second RefreshAccount sends no request with the rejected bearer", function()
      seed(ORG_A, TOKEN_OLD)
      Mocks.push_response({ content = Fixtures.load("auth/users_self_unauthorized") })
      RefreshAccount(account(ORG_A), 0)

      local requests_before = #Mocks._captured_requests
      local result = RefreshAccount(account(ORG_A), 0)

      assert.equals(M_i18n.t("error.session_expired"), result)
      assert.equals(requests_before, #Mocks._captured_requests)
    end)

    it("forgets a bearer that exists only as a flat entry", function()
      seed(ORG_A, TOKEN_OLD)
      LocalStorage.zettle = nil
      Mocks.push_response({ content = Fixtures.load("auth/users_self_unauthorized") })

      RefreshAccount(account(ORG_A), 0)

      assert.is_nil(M_auth.cached_token(ORG_A))
      assert.is_false(storage_contains(TOKEN_OLD))
    end)

    it("a rate-limited resource call keeps the bearer", function()
      seed(ORG_A, TOKEN_OLD)
      Mocks.push_response({ content = Fixtures.load("auth/token_rate_limited") })
      Mocks.push_response({ content = Fixtures.load("auth/token_rate_limited") })

      local result = RefreshAccount(account(ORG_A), 0)

      assert.equals(M_i18n.t("error.rate_limit"), result)
      assert.equals(TOKEN_OLD, M_auth.cached_token(ORG_A))
    end)

    it("a network failure on a resource call keeps the bearer", function()
      seed(ORG_A, TOKEN_OLD)
      for _ = 1, 3 do Mocks.push_response({ content = "" }) end

      local result = RefreshAccount(account(ORG_A), 0)

      assert.is_string(result)
      assert.equals(TOKEN_OLD, M_auth.cached_token(ORG_A))
    end)
  end)

  -- -------------------------------------------------------------------------
  -- M_auth.invalidate / M_auth.invalidate_all
  -- -------------------------------------------------------------------------
  describe("M_auth.invalidate", function()

    it("ignores a merchant without a cache entry and creates nothing", function()
      M_auth.invalidate("org-unknown")

      assert.is_nil(LocalStorage.zettle)
      assert.is_nil(LocalStorage["zettle:org-unknown"])
    end)

    it("ignores nil, empty and non-string arguments", function()
      seed(ORG_A, TOKEN_OLD)

      M_auth.invalidate(nil)
      M_auth.invalidate("")
      M_auth.invalidate(42)

      assert.equals(TOKEN_OLD, M_auth.cached_token(ORG_A))
    end)

    it("leaves the entries of other merchants alone", function()
      seed("org-1", TOKEN_OLD)
      seed("org-2", TOKEN_NEW)

      M_auth.invalidate("org-1")

      assert.is_nil(M_auth.cached_token("org-1"))
      assert.equals(TOKEN_NEW, M_auth.cached_token("org-2"))
    end)

    it("removes an unreadable flat entry instead of keeping it", function()
      LocalStorage["zettle:org-1"] = '{"access_token":"' .. TOKEN_OLD .. '"'  -- truncated JSON

      M_auth.invalidate("org-1")

      assert.is_nil(LocalStorage["zettle:org-1"])
      assert.is_false(storage_contains(TOKEN_OLD))
    end)

    it("removes an entry that exists only in the nested table", function()
      LocalStorage.zettle = { ["org-1"] = { access_token = TOKEN_OLD, expires_at = os.time() + 3600 } }

      M_auth.invalidate("org-1")

      assert.is_nil(LocalStorage.zettle["org-1"])
      assert.is_nil(LocalStorage["zettle:org-1"])
    end)

    it("invalidate_all removes the entry of every cached merchant", function()
      seed("org-1", TOKEN_OLD)
      seed("org-2", TOKEN_NEW)
      LocalStorage.zettle["org-2"] = nil  -- org-2 survives only as a flat entry

      M_auth.invalidate_all()

      assert.is_nil(M_auth.cached_token("org-1"))
      assert.is_nil(M_auth.cached_token("org-2"))
      assert.is_false(storage_contains(TOKEN_OLD))
      assert.is_false(storage_contains(TOKEN_NEW))
    end)

    it("has_other_merchant is false when nothing is cached", function()
      assert.is_false(M_auth.has_other_merchant("org-1"))
    end)

    it("has_other_merchant is false when only the same merchant is cached", function()
      seed("org-1", TOKEN_OLD)
      assert.is_false(M_auth.has_other_merchant("org-1"))
    end)

    it("has_other_merchant is true when only another merchant is cached (nested and flat)", function()
      seed("org-2", TOKEN_NEW)
      assert.is_true(M_auth.has_other_merchant("org-1"))
    end)

    it("has_other_merchant is true for a flat-only entry of another merchant", function()
      seed("org-2", TOKEN_NEW)
      LocalStorage.zettle["org-2"] = nil
      assert.is_true(M_auth.has_other_merchant("org-1"))
    end)

    it("has_other_merchant is true for a nested-only entry of another merchant", function()
      LocalStorage.zettle = { ["org-2"] = { access_token = TOKEN_NEW } }
      assert.is_true(M_auth.has_other_merchant("org-1"))
    end)

    it("has_other_merchant is false when the same and another merchant are cached", function()
      seed("org-1", TOKEN_OLD)
      seed("org-2", TOKEN_NEW)
      assert.is_false(M_auth.has_other_merchant("org-1"))
    end)

    it("invalidate_all tolerates a LocalStorage that is not a table", function()
      _G.LocalStorage = nil

      assert.has_no.errors(function() M_auth.invalidate_all() end)
    end)
  end)
end)
