-- spec/i18n_spec.lua
-- Tests for M_i18n.t() — German default strings, interpolation, fallback,
-- and DE/EN key-parity (I18N-02, I18N-03).
--
-- Loading strategy: Mocks.setup() + dofile("dist/paypal-pos.lua").
-- The artifact is built once before the suite runs.

local Mocks = require("spec.helpers.mm_mocks")

-- Build a fresh artifact once for the whole suite.
do
  local ok, _, code = os.execute("lua tools/build.lua 2>/dev/null")
  if not ok or code ~= 0 then
    error("i18n_spec: failed to build dist/paypal-pos.lua before suite")
  end
end

-- Load the artifact into the current environment once.
-- Called inside a setup block so Mocks are in place when WebBanking{} runs.
local function load_artifact()
  dofile("dist/paypal-pos.lua")
end

-- ---------------------------------------------------------------------------
describe("M_i18n.t()", function()

  setup(function()
    Mocks.setup()
    load_artifact()
  end)

  teardown(function()
    Mocks.teardown()
  end)

  -- -------------------------------------------------------------------------
  it("returns German strings by default", function()
    assert.equals("Kartenzahlung", M_i18n.t("transaction.name.sale"))
  end)

  it("interpolates positional arguments via string.format", function()
    -- The em-dash in "PayPal POS — %s" is U+2014 (three UTF-8 bytes: 0xE2 0x80 0x94).
    assert.equals("PayPal POS \xE2\x80\x94 Test-H\xC3\xA4ndler",
                  M_i18n.t("account.name", "Test-Händler"))
  end)

  it("falls back to the key literal for missing keys", function()
    assert.equals("nonexistent.key", M_i18n.t("nonexistent.key"))
  end)

  it("STRINGS.en covers every STRINGS.de key", function()
    local de = M_i18n._strings.de
    local en = M_i18n._strings.en
    for k in pairs(de) do
      assert.is_not_nil(en[k],
        "key '" .. k .. "' is present in STRINGS.de but missing from STRINGS.en")
    end
  end)

  it("STRINGS.de covers every STRINGS.en key", function()
    local de = M_i18n._strings.de
    local en = M_i18n._strings.en
    for k in pairs(en) do
      assert.is_not_nil(de[k],
        "key '" .. k .. "' is present in STRINGS.en but missing from STRINGS.de")
    end
  end)

  it("_locale reports 'de'", function()
    assert.equals("de", M_i18n._locale)
  end)

end)

-- ---------------------------------------------------------------------------
describe("M_i18n.t() Phase 3 account.purpose.* keys (D-34 / D-35 / I18N-01)", function()

  setup(function()
    Mocks.setup()
    load_artifact()
  end)

  teardown(function()
    Mocks.teardown()
  end)

  it("account.purpose.gross returns German Brutto line", function()
    assert.equals("Brutto: 9,95 \xe2\x82\xac", M_i18n.t("account.purpose.gross", "9,95"),
      "expected 'Brutto: 9,95 €'")
  end)

  it("account.purpose.vat returns German MwSt line", function()
    assert.equals("MwSt: 1,59 \xe2\x82\xac", M_i18n.t("account.purpose.vat", "1,59"),
      "expected 'MwSt: 1,59 €'")
  end)

  it("account.purpose.tip returns German Trinkgeld line", function()
    assert.equals("Trinkgeld: 1,00 \xe2\x82\xac", M_i18n.t("account.purpose.tip", "1,00"),
      "expected 'Trinkgeld: 1,00 €'")
  end)

  it("account.purpose.net returns German Netto line", function()
    assert.equals("Netto: 7,36 \xe2\x82\xac", M_i18n.t("account.purpose.net", "7,36"),
      "expected 'Netto: 7,36 €'")
  end)

  it("account.purpose.refund_for returns German Rückerstattung line", function()
    assert.equals("R\xc3\xbcckerstattung zu Beleg #1001", M_i18n.t("account.purpose.refund_for", "1001"),
      "expected 'Rückerstattung zu Beleg #1001'")
  end)

  it("account.purpose.receipt_number returns German Beleg line", function()
    assert.equals("Beleg #1001", M_i18n.t("account.purpose.receipt_number", "1001"),
      "expected 'Beleg #1001'")
  end)

  it("account.name.card_payment returns German Kartenzahlung", function()
    assert.equals("Kartenzahlung", M_i18n.t("account.name.card_payment"),
      "expected 'Kartenzahlung'")
  end)

end)

-- ---------------------------------------------------------------------------
describe("M_i18n.t() Plan 04-02 fee / payout / payment-method keys (D-49 / D-57 / PAYOUT-02)", function()

  setup(function()
    Mocks.setup()
    load_artifact()
  end)

  teardown(function()
    Mocks.teardown()
  end)

  -- ----- de table (normative) -----

  it("de account.name.fee = 'Gebühr'", function()
    assert.equals("Geb\xc3\xbchr", M_i18n._strings.de["account.name.fee"])
  end)

  it("de account.name.fee_aggregate = 'PayPal POS Transaktionsgebühren'", function()
    assert.equals("PayPal POS Transaktionsgeb\xc3\xbchren",
      M_i18n._strings.de["account.name.fee_aggregate"])
  end)

  it("de account.name.payout = 'Auszahlung an Bankkonto'", function()
    assert.equals("Auszahlung an Bankkonto", M_i18n._strings.de["account.name.payout"])
  end)

  it("de account.purpose.fee_label = 'Gebühr'", function()
    assert.equals("Geb\xc3\xbchr", M_i18n._strings.de["account.purpose.fee_label"])
  end)

  it("de account.purpose.fee_for_receipt interpolates receipt number", function()
    assert.equals("Geb\xc3\xbchr f\xc3\xbcr Beleg #2001",
      M_i18n.t("account.purpose.fee_for_receipt", "2001"))
  end)

  it("de account.purpose.fee_aggregate interpolates count + contains em-dash + 'Tagesaggregat'", function()
    local s = M_i18n.t("account.purpose.fee_aggregate", 3)
    assert.is_truthy(s:find("Tagesaggregat", 1, true))
    assert.is_truthy(s:find("3 Einzelgeb\xc3\xbchren", 1, true))
    -- U+2014 em-dash = \xe2\x80\x94
    assert.is_truthy(s:find("\xe2\x80\x94", 1, true), "must contain em-dash")
  end)

  it("de account.purpose.payment_method.kontaktlos = 'kontaktlos'", function()
    assert.equals("kontaktlos", M_i18n._strings.de["account.purpose.payment_method.kontaktlos"])
  end)

  it("de account.purpose.payment_method.chip = 'Chip'", function()
    assert.equals("Chip", M_i18n._strings.de["account.purpose.payment_method.chip"])
  end)

  it("de account.purpose.payment_method.swipe = 'Magnetstreifen'", function()
    assert.equals("Magnetstreifen", M_i18n._strings.de["account.purpose.payment_method.swipe"])
  end)

  it("de account.purpose.payment_method.ecommerce = 'Online'", function()
    assert.equals("Online", M_i18n._strings.de["account.purpose.payment_method.ecommerce"])
  end)

  it("de account.purpose.payment_method.manual = 'Manuell'", function()
    assert.equals("Manuell", M_i18n._strings.de["account.purpose.payment_method.manual"])
  end)

  it("de account.purpose.payment_method.unknown = 'unbekannt'", function()
    assert.equals("unbekannt", M_i18n._strings.de["account.purpose.payment_method.unknown"])
  end)

  -- ----- en table (parity / technical fallback) -----

  it("en account.name.fee = 'Fee'", function()
    assert.equals("Fee", M_i18n._strings.en["account.name.fee"])
  end)

  it("en account.name.fee_aggregate = 'PayPal POS Transaction Fees'", function()
    assert.equals("PayPal POS Transaction Fees", M_i18n._strings.en["account.name.fee_aggregate"])
  end)

  it("en account.name.payout = 'Payout to Bank Account'", function()
    assert.equals("Payout to Bank Account", M_i18n._strings.en["account.name.payout"])
  end)

  it("en account.purpose.fee_label = 'Fee'", function()
    assert.equals("Fee", M_i18n._strings.en["account.purpose.fee_label"])
  end)

  it("en account.purpose.fee_for_receipt interpolates receipt number", function()
    assert.equals("Fee for receipt #2001",
      M_i18n._strings.en["account.purpose.fee_for_receipt"]:format("2001"))
  end)

  it("en account.purpose.fee_aggregate contains 'Daily aggregate' + count", function()
    local en_template = M_i18n._strings.en["account.purpose.fee_aggregate"]
    local s = en_template:format(5)
    assert.is_truthy(s:find("Daily aggregate", 1, true))
    assert.is_truthy(s:find("5 individual fees", 1, true))
  end)

  it("en account.purpose.payment_method.kontaktlos = 'contactless'", function()
    assert.equals("contactless", M_i18n._strings.en["account.purpose.payment_method.kontaktlos"])
  end)

  it("en account.purpose.payment_method.chip = 'Chip'", function()
    assert.equals("Chip", M_i18n._strings.en["account.purpose.payment_method.chip"])
  end)

  it("en account.purpose.payment_method.swipe = 'Magstripe'", function()
    assert.equals("Magstripe", M_i18n._strings.en["account.purpose.payment_method.swipe"])
  end)

  it("en account.purpose.payment_method.ecommerce = 'Online'", function()
    assert.equals("Online", M_i18n._strings.en["account.purpose.payment_method.ecommerce"])
  end)

  it("en account.purpose.payment_method.manual = 'Manual'", function()
    assert.equals("Manual", M_i18n._strings.en["account.purpose.payment_method.manual"])
  end)

  it("en account.purpose.payment_method.unknown = 'unknown'", function()
    assert.equals("unknown", M_i18n._strings.en["account.purpose.payment_method.unknown"])
  end)

end)

describe("M_i18n.t() readable error texts (issue #114)", function()
  setup(function()
    Mocks.setup()
    load_artifact()
  end)
  teardown(function()
    Mocks.teardown()
  end)

  local function count(s)
    local _, n = s:gsub("%%%%", ""):gsub("%%[%a]", "")
    return n
  end

  it("de texts are the agreed wording", function()
    assert.equals("Netzwerkfehler (HTTP 502)", M_i18n.t("error.network", "502"))
    assert.equals(
      "Unerwartete Antwort von PayPal POS \xe2\x80\x94 bitte sp\xc3\xa4ter erneut versuchen.",
      M_i18n.t("error.unexpected_response"))
    assert.equals(
      "Der hinterlegte API-Key geh\xc3\xb6rt zu einem anderen H\xc3\xa4ndler \xe2\x80\x94"
      .. " bitte den passenden API-Key eintragen oder das Konto neu einrichten.",
      M_i18n.t("error.other_merchant"))
  end)

  it("de and en have the same placeholder counts for the error keys", function()
    local de, en = M_i18n._strings.de, M_i18n._strings.en
    local keys = { "error.network", "error.no_response", "error.unexpected_response",
      "error.too_many_pages", "error.account_missing", "error.other_merchant" }
    for _, key in ipairs(keys) do
      assert.is_string(de[key], key)
      assert.is_string(en[key], key)
      assert.equals(count(de[key]), count(en[key]), key)
    end
    assert.equals(1, count(de["error.network"]))
    assert.equals(0, count(de["error.no_response"]))
  end)

  it("no error text shows an internal token", function()
    for _, lang in ipairs({ "de", "en" }) do
      for key, text in pairs(M_i18n._strings[lang]) do
        if key:find("^error%.") then
          for _, token in ipairs({ "bad_page", "max_pages", "missing_account" }) do
            assert.is_nil(text:find(token, 1, true), lang .. " " .. key)
          end
        end
      end
    end
  end)
end)

describe("M_i18n.t() update.available_nolink (MM-C-12)", function()
  setup(function()
    Mocks.setup()
    load_artifact()
  end)
  teardown(function()
    Mocks.teardown()
  end)

  it("de link-less notice has two placeholders and no URL slot", function()
    assert.equals(
      "Update verf\xc3\xbcgbar: v1.2.3 (installiert: v1.0.0) \xe2\x80\x94 siehe GitHub-Releases der Extension.",
      string.format(M_i18n.t("update.available_nolink"), "v1.2.3", "v1.0.0"))
  end)

  it("de notice with link keeps three placeholders in order latest, installed, url", function()
    assert.equals("Update verf\xc3\xbcgbar: v1.2.3 (installiert: v1.0.0) \xe2\x80\x94 https://x",
      string.format(M_i18n.t("update.available"), "v1.2.3", "v1.0.0", "https://x"))
  end)

  it("de up-to-date notice reads as a full sentence", function()
    assert.equals("Die Extension ist aktuell (Version v1.0.0)",
      string.format(M_i18n.t("update.up_to_date"), "v1.0.0"))
  end)

  -- Placeholder arity must match src/update.lua (_notice passes 3 / 2 args).
  it("de and en update notices have identical placeholder counts", function()
    local function count(s)
      local _, n = s:gsub("%%%%", ""):gsub("%%[%a]", "")
      return n
    end
    local de, en = M_i18n._strings.de, M_i18n._strings.en
    assert.equals(3, count(de["update.available"]))
    assert.equals(count(de["update.available"]), count(en["update.available"]))
    assert.equals(2, count(de["update.available_nolink"]))
    assert.equals(count(de["update.available_nolink"]), count(en["update.available_nolink"]))
    assert.equals(count(de["update.up_to_date"]), count(en["update.up_to_date"]))
  end)

  it("en key exists for parity", function()
    assert.is_string(M_i18n._strings.en["update.available_nolink"])
  end)
end)
