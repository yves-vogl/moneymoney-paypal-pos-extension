-- spec/mapping_timestamps_spec.lua
-- Issue #106: MM-C-01 (no os.time() fallback for bookingDate), MM-C-14 (ISO-8601
-- offsets + month-length validation), MM-C-16 (refunds always negative).
-- luacheck: ignore 631

local Mocks = require("spec.helpers.mm_mocks")

do
  local ok, _, code = os.execute("lua tools/build.lua 2>/dev/null")
  if not ok or code ~= 0 then
    error("mapping_timestamps_spec: failed to build dist/paypal-pos.lua before suite")
  end
end

describe("M_mapping timestamps and refund sign (issue #106)", function()

  before_each(function()
    Mocks.setup()
    dofile("dist/paypal-pos.lua")
  end)

  after_each(function()
    Mocks.teardown()
  end)

  local function base_purchase(ts)
    return {
      purchaseUUID1  = "uuid-ts-0001",
      amount         = 500,
      vatAmount      = 0,
      currency       = "EUR",
      timestamp      = ts,
      purchaseNumber = 1,
      payments       = {},
    }
  end

  local function warned()
    for _, line in ipairs(Mocks._captured_prints) do
      if line:find("[WARN]", 1, true) then return true end
    end
    return false
  end

  -- -------------------------------------------------------------------------
  -- MM-C-14: parser
  -- -------------------------------------------------------------------------
  describe("parse_iso8601_utc (MM-C-14)", function()
    local function p(s) return M_mapping.parse_iso8601_utc(s) end

    it("parses known epochs exactly", function()
      assert.equals(86400, p("1970-01-02T00:00:00Z"))
      assert.equals(951868800, p("2000-03-01T00:00:00Z"))
    end)

    it("treats Z, +0000, +00:00 as identical UTC", function()
      local z = p("2026-06-01T10:30:00Z")
      assert.is_number(z)
      assert.equals(z, p("2026-06-01T10:30:00.000+0000"))
      assert.equals(z, p("2026-06-01T10:30:00+00:00"))
      assert.equals(z, p("2026-06-01T10:30:00.123Z"))
    end)

    it("applies positive offsets (result is true UTC)", function()
      local z = p("2026-06-01T10:30:00Z")
      assert.equals(z - 7200, p("2026-06-01T10:30:00+02:00"))
      assert.equals(z - 7200, p("2026-06-01T10:30:00.000+0200"))
      assert.equals(z - (5 * 3600 + 1800), p("2026-06-01T10:30:00+05:30"))
    end)

    it("applies negative offsets", function()
      local z = p("2026-06-01T10:30:00Z")
      assert.equals(z + 5 * 3600, p("2026-06-01T10:30:00-05:00"))
      assert.equals(z + 5 * 3600, p("2026-06-01T10:30:00.000-0500"))
    end)

    it("rejects a missing suffix and other suffixes", function()
      assert.is_nil(p("2026-06-01T10:30:00"))
      assert.is_nil(p("2026-06-01T10:30:00 UTC"))
      assert.is_nil(p("2026-06-01T10:30:00+2"))
      assert.is_nil(p("2026-06-01T10:30:00+02:0"))
      assert.is_nil(p("2026-06-01T10:30:00Zjunk"))
      assert.is_nil(p("2026-06-01T10:30:00+0200junk"))
    end)

    it("rejects out-of-range offsets", function()
      assert.is_nil(p("2026-06-01T10:30:00+24:00"))
      assert.is_nil(p("2026-06-01T10:30:00+02:60"))
    end)

    it("validates the day against the real month length (leap-aware)", function()
      assert.is_nil(p("2026-02-30T00:00:00Z"))
      assert.is_nil(p("2026-02-29T00:00:00Z"))
      assert.is_number(p("2024-02-29T00:00:00Z"))
      assert.is_nil(p("2100-02-29T00:00:00Z"))
      assert.is_number(p("2000-02-29T00:00:00Z"))
      assert.is_nil(p("2026-04-31T00:00:00Z"))
      assert.is_number(p("2026-04-30T00:00:00Z"))
      assert.is_number(p("2026-01-31T00:00:00Z"))
    end)

    it("rejects out-of-range time fields", function()
      assert.is_nil(p("2026-06-01T24:00:00Z"))
      assert.is_nil(p("2026-06-01T10:60:00Z"))
      assert.is_nil(p("2026-06-01T10:30:61Z"))
    end)
  end)

  -- -------------------------------------------------------------------------
  -- MM-C-01: unparseable / missing timestamp -> nil + warning, never os.time()
  -- -------------------------------------------------------------------------
  describe("no os.time() fallback (MM-C-01)", function()
    local bad = { "garbage", "2026-06-01T10:30:00", "2026-02-30T00:00:00Z", "" }

    it("purchase_to_transaction returns nil and warns for missing timestamp", function()
      assert.is_nil(M_mapping.purchase_to_transaction(base_purchase(nil)))
      assert.is_true(warned())
    end)

    it("purchase_to_transaction returns nil for unparseable timestamps", function()
      for _, ts in ipairs(bad) do
        assert.is_nil(M_mapping.purchase_to_transaction(base_purchase(ts)),
          "expected nil for timestamp " .. ts)
      end
    end)

    it("refund_to_transaction returns nil and warns for missing/unparseable timestamp", function()
      local r = base_purchase(nil)
      r.refund, r.amount = true, -500
      assert.is_nil(M_mapping.refund_to_transaction(r))
      assert.is_true(warned())
      r.timestamp = "garbage"
      assert.is_nil(M_mapping.refund_to_transaction(r))
    end)

    it("fee_to_transaction returns nil and warns for missing/unparseable timestamp", function()
      local f = { originatingTransactionUuid = "u-fee", amount = -30 }
      assert.is_nil(M_mapping.fee_to_transaction(f, nil))
      assert.is_true(warned())
      f.timestamp_iso = "garbage"
      assert.is_nil(M_mapping.fee_to_transaction(f, nil))
    end)

    it("payout_to_transaction returns nil and warns for missing/unparseable timestamp", function()
      local po = { originatingTransactionUuid = "u-po", amount = -1000 }
      assert.is_nil(M_mapping.payout_to_transaction(po))
      assert.is_true(warned())
      po.timestamp_iso = "2026-13-01T00:00:00Z"
      assert.is_nil(M_mapping.payout_to_transaction(po))
    end)

    it("the warning carries no timestamp payload", function()
      M_mapping.purchase_to_transaction(base_purchase("SECRET-PAYLOAD"))
      for _, line in ipairs(Mocks._captured_prints) do
        assert.is_nil(line:find("SECRET-PAYLOAD", 1, true))
      end
    end)

    it("valid offset timestamps still map", function()
      local t = M_mapping.purchase_to_transaction(base_purchase("2026-06-01T10:30:00+02:00"))
      assert.is_table(t)
      assert.is_number(t.bookingDate)
    end)
  end)

  -- -------------------------------------------------------------------------
  -- MM-C-16: refunds always negative
  -- -------------------------------------------------------------------------
  describe("refund sign (MM-C-16)", function()
    local function refund(amount)
      local r = base_purchase("2026-06-01T10:30:00Z")
      r.purchaseUUID1 = "uuid-refund-1"
      r.refund = true
      r.amount = amount
      return r
    end

    it("books a positive API amount as negative", function()
      local t = M_mapping.refund_to_transaction(refund(995))
      assert.is_table(t)
      assert.equals(-9.95, t.amount)
    end)

    it("keeps a negative API amount negative", function()
      assert.equals(-9.95, M_mapping.refund_to_transaction(refund(-995)).amount)
    end)

    it("books a zero amount as zero without error", function()
      assert.equals(0, M_mapping.refund_to_transaction(refund(0)).amount)
    end)
  end)
end)
