-- spec/refresh_window_spec.lua
-- Gating spec for issue #108 (MM-C-06, MM-C-04, MM-C-07, MM-C-10).
--
--   MM-C-06  a fractional `since` must not raise in RefreshAccount.
--   MM-C-04  the refresh window starts at Europe/Berlin local midnight, so the
--            per-day fee aggregate of the first day does not depend on the
--            intra-day `since` of the refresh.
--   MM-C-07  the purchases request asks for limit=1000.
--   MM-C-10  a missing / expired cached token returns error.session_expired.
--
-- The Connection stub filters Finance records by the `start` query parameter
-- the way the server does, so the aggregate assertions exercise the window
-- start that RefreshAccount actually sent.

-- luacheck: globals RefreshAccount LocalStorage M_i18n M_mapping JSON Connection
-- luacheck: ignore 431
-- luacheck: ignore 631
-- luacheck: ignore 122
-- Why: os.time is pinned so the 90-day clamp and the token expiry are
-- deterministic; the original is restored in after_each.

local Mocks    = require("spec.helpers.mm_mocks")
local Fixtures = require("spec.helpers.fixtures")
local dkjson   = require("dkjson")

do
  local ok, _, code = os.execute("lua tools/build.lua 2>/dev/null")
  if not ok or code ~= 0 then
    error("refresh_window_spec: failed to build dist/paypal-pos.lua before suite")
  end
end

-- UTC POSIX anchors (2026). "now" values are far enough from the matching
-- `since` that the 90-day clamp stays out of the way.
local NOW_SUMMER = 1781956800  -- 2026-06-20T12:00:00Z
local NOW_WINTER = 1768910400  -- 2026-01-20T12:00:00Z
local NOW_MARCH  = 1775131200  -- 2026-04-02T12:00:00Z
local NOW_OCT    = 1793361600  -- 2026-10-30T12:00:00Z

local real_os_time = os.time

local function set_now(now)
  os.time = function(t)
    if t ~= nil then return real_os_time(t) end
    return now
  end
end

local function query_param(url, key)
  local raw = url:match("[?&]" .. key .. "=([^&]*)")
  if not raw then return nil end
  return (raw:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end))
end

describe("RefreshAccount refresh window (issue #108)", function()
  local requests

  -- Fee records (Finance API shape). Berlin local 08:00, 12:00, 16:00 on
  -- 2026-06-15 (CEST, UTC+2).
  local FEES_0615 = {
    { ts = "2026-06-15T06:00:00.000+0000", amount = -100, uuid = "fee-0000-0001" },
    { ts = "2026-06-15T10:00:00.000+0000", amount = -120, uuid = "fee-0000-0002" },
    { ts = "2026-06-15T14:00:00.000+0000", amount = -150, uuid = "fee-0000-0003" },
  }

  local function seed_token(orgUuid)
    LocalStorage["zettle:" .. orgUuid] = JSON():set({
      access_token = "AT-VALID",
      expires_at   = os.time() + 7200,
      obtained_at  = os.time(),
      client_id    = "client-x",
      uuid         = "u-1",
      publicName   = "Beispiel Caf\195\169",
    }):json()
  end

  -- Route each request by URL. Finance transactions are filtered by `start`
  -- (lexical compare of the first 19 characters of the ISO timestamp).
  local function install_connection(fees)
    local purchases_empty = Fixtures.load("purchases/purchases_empty")
    local liquid          = Fixtures.load("finance/finance_balance_liquid")
    local preliminary     = Fixtures.load("finance/finance_balance_preliminary")
    _G.Connection = function()
      local conn = {}
      function conn:request(method, url, body, content_type, headers)
        requests[#requests + 1] = { method = method, url = url }
        local content
        if url:find("purchase.izettle.com", 1, true) then
          content = purchases_empty
        elseif url:find("/liquid/balance", 1, true) then
          content = liquid
        elseif url:find("/preliminary/balance", 1, true) then
          content = preliminary
        elseif url:find("/liquid/transactions", 1, true) then
          local start = query_param(url, "start") or ""
          local data = {}
          for _, f in ipairs(fees or {}) do
            if f.ts:sub(1, 19) >= start:sub(1, 19) then
              data[#data + 1] = {
                timestamp                  = f.ts,
                amount                     = f.amount,
                originatorTransactionType  = "PAYMENT_FEE",
                originatingTransactionUuid = f.uuid,
              }
            end
          end
          content = dkjson.encode({ data = data })
        else
          error("refresh_window_spec: unexpected request " .. tostring(url))
        end
        return content, "utf-8", "application/json", nil, {}
      end
      function conn:get(url) return self:request("GET", url) end
      function conn:post(url, body, ct) return self:request("POST", url, body, ct) end
      function conn:close() end
      return conn
    end
  end

  local function find_request(needle)
    for _, r in ipairs(requests) do
      if r.url:find(needle, 1, true) then return r end
    end
    return nil
  end

  local function run_refresh(now, since, fees, org)
    set_now(now)
    org = org or "org-window"
    seed_token(org)
    requests = {}
    install_connection(fees)
    local account = { accountNumber = org, currency = "EUR", balance = 0 }
    return RefreshAccount(account, since)
  end

  before_each(function()
    Mocks.setup()
    dofile("dist/paypal-pos.lua")
  end)

  after_each(function()
    os.time = real_os_time
    Mocks.teardown()
  end)

  describe("M_mapping.berlin_day_start_utc", function()
    it("returns Berlin midnight as UTC in summer (CEST)", function()
      assert.equals(1781474400, M_mapping.berlin_day_start_utc(1781506800)) -- 2026-06-14T22:00:00Z
    end)

    it("returns Berlin midnight as UTC in winter (CET)", function()
      assert.equals(1768431600, M_mapping.berlin_day_start_utc(1768467600)) -- 2026-01-14T23:00:00Z
    end)

    it("uses the offset at midnight on the spring-forward day (2026-03-29)", function()
      -- since = 10:00 Berlin (CEST); midnight itself is still CET.
      assert.equals(1774738800, M_mapping.berlin_day_start_utc(1774771200)) -- 2026-03-28T23:00:00Z
    end)

    it("uses the offset at midnight on the fall-back day (2026-10-25)", function()
      -- since = 10:00 Berlin (CET); midnight itself is still CEST.
      assert.equals(1792879200, M_mapping.berlin_day_start_utc(1792918800)) -- 2026-10-24T22:00:00Z
    end)

    it("is a fixed point for an exact Berlin midnight", function()
      assert.equals(1781474400, M_mapping.berlin_day_start_utc(1781474400))
    end)

    it("floors a fractional input and returns an integer", function()
      local r = M_mapping.berlin_day_start_utc(1781506800.75)
      assert.equals(1781474400, r)
      assert.equals("integer", math.type(r))
    end)
  end)

  describe("startDate sent to the API", function()
    it("summer: startDate is the UTC instant of Berlin 00:00", function()
      -- since = 2026-06-15 09:00 Berlin
      run_refresh(NOW_SUMMER, 1781506800, {})
      assert.equals("2026-06-14T22:00:00Z",
        query_param(find_request("purchase.izettle.com").url, "startDate"))
      assert.equals("2026-06-14T22:00:00",
        query_param(find_request("/liquid/transactions").url, "start"))
    end)

    it("winter: startDate is the UTC instant of Berlin 00:00", function()
      -- since = 2026-01-15 10:00 Berlin
      run_refresh(NOW_WINTER, 1768467600, {})
      assert.equals("2026-01-14T23:00:00Z",
        query_param(find_request("purchase.izettle.com").url, "startDate"))
      assert.equals("2026-01-14T23:00:00",
        query_param(find_request("/liquid/transactions").url, "start"))
    end)

    it("spring-forward day 2026-03-29: midnight is CET", function()
      run_refresh(NOW_MARCH, 1774771200, {})
      assert.equals("2026-03-28T23:00:00Z",
        query_param(find_request("purchase.izettle.com").url, "startDate"))
      assert.equals("2026-03-28T23:00:00",
        query_param(find_request("/liquid/transactions").url, "start"))
    end)

    it("fall-back day 2026-10-25: midnight is CEST", function()
      run_refresh(NOW_OCT, 1792918800, {})
      assert.equals("2026-10-24T22:00:00Z",
        query_param(find_request("purchase.izettle.com").url, "startDate"))
      assert.equals("2026-10-24T22:00:00",
        query_param(find_request("/liquid/transactions").url, "start"))
    end)

    it("a fractional since does not raise and is floored to Berlin midnight", function()
      local result
      assert.has_no.errors(function()
        result = run_refresh(NOW_SUMMER, 1781506800.5, {})
      end)
      assert.is_table(result)
      assert.equals("2026-06-14T22:00:00Z",
        query_param(find_request("purchase.izettle.com").url, "startDate"))
    end)

    it("the 90-day clamp is floored to Berlin midnight as well", function()
      -- since = 0 -> clamped to now - 90d; the window must still start at midnight.
      run_refresh(NOW_SUMMER, 0, {})
      local start = query_param(find_request("purchase.izettle.com").url, "startDate")
      assert.is_truthy(start:match("^%d%d%d%d%-%d%d%-%d%dT2[23]:00:00Z$"),
        "clamped startDate must be a Berlin midnight (22:00Z or 23:00Z), got " .. tostring(start))
    end)
  end)

  describe("per-day fee aggregate", function()
    local function aggregate_rows(result)
      local rows = {}
      for _, t in ipairs(result.transactions or {}) do
        if t.transactionCode == "zettle:fee:aggregate:2026-06-15" then
          rows[#rows + 1] = { amount = t.amount, purpose = t.purpose, bookingDate = t.bookingDate }
        end
      end
      return rows
    end

    it("two refreshes with different intra-day since values emit identical aggregate rows", function()
      local r1 = run_refresh(NOW_SUMMER, 1781506800, FEES_0615) -- 09:00 Berlin
      local r2 = run_refresh(NOW_SUMMER, 1781528400, FEES_0615) -- 15:00 Berlin
      local a1, a2 = aggregate_rows(r1), aggregate_rows(r2)
      assert.equals(1, #a1)
      assert.equals(1, #a2)
      assert.equals(a1[1].amount, a2[1].amount)
      assert.equals(a1[1].purpose, a2[1].purpose)
      assert.equals(a1[1].bookingDate, a2[1].bookingDate)
      -- all three fees of the day are inside the aggregate: -3.70 EUR
      assert.is_true(math.abs(a1[1].amount - (-3.70)) < 1e-9)
    end)
  end)

  describe("purchases page size", function()
    it("the purchases request carries limit=1000", function()
      run_refresh(NOW_SUMMER, 1781506800, {})
      assert.equals("1000", query_param(find_request("purchase.izettle.com").url, "limit"))
    end)
  end)

  describe("missing or expired cached token", function()
    it("returns error.session_expired when no token is cached", function()
      set_now(NOW_SUMMER)
      requests = {}
      install_connection({})
      local result = RefreshAccount({ accountNumber = "org-no-token", currency = "EUR", balance = 0 }, 0)
      assert.equals("Sitzung abgelaufen \xE2\x80\x94 bitte den Abruf erneut starten.", result)
      assert.equals(M_i18n.t("error.session_expired"), result)
      assert.equals(0, #requests, "no HTTP request without a token")
    end)

    it("returns error.session_expired when the cached token is expired", function()
      set_now(NOW_SUMMER)
      LocalStorage["zettle:org-expired"] = JSON():set({
        access_token = "AT-OLD",
        expires_at   = NOW_SUMMER - 10,
        obtained_at  = NOW_SUMMER - 7210,
        client_id    = "client-x",
        uuid         = "u-1",
        publicName   = "Beispiel Caf\195\169",
      }):json()
      requests = {}
      install_connection({})
      local result = RefreshAccount({ accountNumber = "org-expired", currency = "EUR", balance = 0 }, 0)
      assert.equals(M_i18n.t("error.session_expired"), result)
    end)
  end)
end)
