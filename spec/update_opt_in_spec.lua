-- spec/update_opt_in_spec.lua
-- Maintainer decision 2026-12-11: the GitHub update check is OPT-IN, runs
-- AFTER the data fetch at the end of a successful RefreshAccount, and fails
-- silently. Gates:
--   * default (no opt-in): zero Connection requests to api.github.com
--   * opt-in via credential field 2 ("ein"): check runs after the Zettle
--     fetches (call-order assertion)
--   * a throwing or failing update check never changes the returned result
--   * error paths (fetch error) never trigger the update check

-- luacheck: globals RefreshAccount InitializeSession2 LocalStorage JSON M_update M_i18n VERSION_TAG
-- luacheck: ignore 431

local Mocks    = require("spec.helpers.mm_mocks")
local Fixtures = require("spec.helpers.fixtures")

do
  local ok, _, code = os.execute("lua tools/build.lua 2>/dev/null")
  if not ok or code ~= 0 then
    error("update_opt_in_spec: failed to build dist/paypal-pos.lua before suite")
  end
end

local ORG = "org-update-optin"

local function seed_token()
  LocalStorage["zettle:" .. ORG] = JSON():set({
    access_token = "AT-VALID",
    expires_at   = os.time() + 7200,
    obtained_at  = os.time(),
    client_id    = "client-x",
    uuid         = "u-1",
    publicName   = "Beispiel Caf\xc3\xa9",
  }):json()
end

local function queue_zettle_success()
  Mocks.push_response({ content = Fixtures.load("purchases/purchase_simple_sale") })
  Mocks.push_response({ content = Fixtures.load("finance/finance_balance_liquid") })
  Mocks.push_response({ content = Fixtures.load("finance/finance_balance_preliminary") })
  Mocks.push_response({ content = Fixtures.load("finance/finance_empty") })
end

local GITHUB_RELEASE = '{"tag_name":"v9.9.9","prerelease":false,"draft":false,'
  .. '"html_url":"https://github.com/yves-vogl/moneymoney-paypal-pos-extension/releases/tag/v9.9.9"}'

local function github_requests()
  local n = 0
  for _, req in ipairs(Mocks._captured_requests) do
    if type(req.url) == "string" and req.url:find("api.github.com", 1, true) then
      n = n + 1
    end
  end
  return n
end

describe("update check is opt-in and runs after the data fetch", function()
  before_each(function()
    Mocks.setup()
    _G.MM = _G.MM or {}
    _G.MM.sleep = function(_) end
    dofile("dist/paypal-pos.lua")
    -- Dev builds resolve VERSION_TAG to "DEV" which suppresses the check;
    -- pin a real tag so the opt-in gate is what is under test.
    _G.VERSION_TAG = "v1.0.0"
    -- LocalStorage may carry an update cache from a previously loaded spec.
    LocalStorage.update_check = nil
    seed_token()
  end)

  after_each(function()
    Mocks.teardown()
  end)

  it("default: makes no request to api.github.com", function()
    queue_zettle_success()
    -- A release body is queued; any leak past the gate would consume it.
    Mocks.push_response({ content = GITHUB_RELEASE })
    local result = RefreshAccount({ accountNumber = ORG, currency = "EUR", balance = 0 }, 0)
    assert.is_table(result)
    assert.equals(0, github_requests())
    assert.is_nil(LocalStorage.update_check)
  end)

  it("InitializeSession2 stores credential field 2 as M_update.OPT_IN", function()
    InitializeSession2(ProtocolWebBanking, "PayPal POS", 1, { "", "ein" }, false)
    assert.equals("ein", M_update.OPT_IN)
  end)

  it("opted in: update check runs AFTER all Zettle fetches and prints the notice", function()
    M_update.OPT_IN = "ein"
    queue_zettle_success()
    Mocks.push_response({ content = GITHUB_RELEASE })

    local result = RefreshAccount({ accountNumber = ORG, currency = "EUR", balance = 0 }, 0)
    assert.is_table(result)
    assert.is_table(result.transactions)

    local first_github, last_zettle
    for i, req in ipairs(Mocks._captured_requests) do
      if req.url:find("api.github.com", 1, true) then
        first_github = first_github or i
      else
        last_zettle = i
      end
    end
    assert.is_not_nil(first_github, "opted-in check must contact api.github.com")
    assert.is_true(first_github > last_zettle,
      "update check must come after every Zettle request")

    local printed = table.concat(Mocks._captured_status, "\n")
    assert.is_truthy(printed:find("v9.9.9", 1, true))
  end)

  it("opted in: a throwing update check does not change the returned transactions", function()
    M_update.OPT_IN = "ein"
    queue_zettle_success()
    local baseline = RefreshAccount({ accountNumber = ORG, currency = "EUR", balance = 0 }, 0)

    Mocks._captured_requests = {}
    queue_zettle_success()
    M_update.check = function() error("boom: simulated update failure") end
    local result = RefreshAccount({ accountNumber = ORG, currency = "EUR", balance = 0 }, 0)
    assert.is_table(result)
    assert.are.same(baseline, result)
  end)

  it("opted in: an unreachable GitHub (empty body) still returns the transactions", function()
    M_update.OPT_IN = "ein"
    queue_zettle_success()
    Mocks.push_response({ content = "" })
    local result = RefreshAccount({ accountNumber = ORG, currency = "EUR", balance = 0 }, 0)
    assert.is_table(result)
    assert.is_table(result.transactions)
  end)

  it("opted in: no update check when the data fetch fails", function()
    M_update.OPT_IN = "ein"
    Mocks.push_response({ content = '{"error":"unauthorized"}' })
    Mocks.push_response({ content = GITHUB_RELEASE })
    local result = RefreshAccount({ accountNumber = ORG, currency = "EUR", balance = 0 }, 0)
    assert.is_string(result)
    assert.equals(0, github_requests())
  end)
end)
