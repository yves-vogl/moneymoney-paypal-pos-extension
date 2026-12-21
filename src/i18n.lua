-- src/i18n.lua
-- Ownership: I18N-02 (German primary string table), I18N-03 (English parity table).
-- Locale is hard-coded to "de" in v1. M_i18n.t(key, ...) is the sole access point.

local STRINGS = {
  de = {
    ["account.name"]              = "PayPal POS — %s",
    ["transaction.name.sale"]     = "Kartenzahlung",
    ["account.purpose.gross"]         = "Brutto: %s €",
    ["account.purpose.vat"]           = "MwSt: %s €",
    ["account.purpose.tip"]           = "Trinkgeld: %s €",
    ["account.purpose.net"]           = "Netto: %s €",
    ["account.purpose.refund_for"]    = "Rückerstattung zu Beleg #%s",
    ["account.purpose.receipt_number"]= "Beleg #%s",
    ["account.name.card_payment"]     = "Kartenzahlung",
    -- Plan 04-02: fee / payout names + fee purpose templates (D-49, FEE-01..03, PAYOUT-02)
    ["account.name.fee"]                              = "Geb\xc3\xbchr",
    ["account.name.fee_aggregate"]                    = "PayPal POS Transaktionsgeb\xc3\xbchren",
    ["account.name.payout"]                           = "Auszahlung an Bankkonto",
    ["account.purpose.fee_label"]                     = "Geb\xc3\xbchr",
    ["account.purpose.fee_for_receipt"]               = "Geb\xc3\xbchr f\xc3\xbcr Beleg #%s",
    ["account.purpose.fee_aggregate"] =
      "Tagesaggregat \xe2\x80\x94 %d Einzelgeb\xc3\xbchren \xe2\x80\x94"
      .. " Detail-Verkn\xc3\xbcpfung nicht verf\xc3\xbcgbar",
    -- Plan 04-02: payment-method German labels for the SALE-07 card-tail line (Plan 04-04 consumes)
    ["account.purpose.payment_method.kontaktlos"]     = "kontaktlos",
    ["account.purpose.payment_method.chip"]           = "Chip",
    ["account.purpose.payment_method.swipe"]          = "Magnetstreifen",
    ["account.purpose.payment_method.ecommerce"]      = "Online",
    ["account.purpose.payment_method.manual"]         = "Manuell",
    ["account.purpose.payment_method.unknown"]        = "unbekannt",
    ["error.invalid_grant"]       =
      "Anmeldung fehlgeschlagen: API-Key wurde abgelehnt \xe2\x80\x94 bitte in MoneyMoney pr\xc3\xbcfen.",
    ["error.network"]             = "Netzwerkfehler (HTTP %s)",
    ["error.no_response"]       =
      "Keine verwertbare Antwort von PayPal POS \xe2\x80\x94"
      .. " bitte sp\xc3\xa4ter erneut versuchen oder die Internetverbindung pr\xc3\xbcfen.",
    ["error.unexpected_response"] =
      "Unerwartete Antwort von PayPal POS \xe2\x80\x94 bitte sp\xc3\xa4ter erneut versuchen.",
    ["error.too_many_pages"]      =
      "Abruf abgebrochen \xe2\x80\x94 PayPal POS lieferte mehr Seiten, als die Extension"
      .. " in einem Durchlauf verarbeitet.",
    ["error.account_missing"]     =
      "Die Kontodaten sind unvollst\xc3\xa4ndig \xe2\x80\x94 bitte das Konto in MoneyMoney neu einrichten.",
    ["error.other_merchant"]      =
      "Der hinterlegte API-Key geh\xc3\xb6rt zu einem anderen H\xc3\xa4ndler \xe2\x80\x94"
      .. " bitte den passenden API-Key eintragen oder das Konto neu einrichten.",
    ["error.rate_limit"]          = "Anfragelimit erreicht — bitte später erneut versuchen.",
    ["error.session_expired"]     =
      "Sitzung abgelaufen \xe2\x80\x94 bitte den Abruf erneut starten.",
    -- Plan 05-02: Phase-5 resilience error strings (D-69 shrunk per RESEARCH §6 — only 2 new keys)
    ["error.server_busy"]         =
      "PayPal-POS-Server zurzeit nicht erreichbar \xe2\x80\x94 bitte sp\xc3\xa4ter erneut versuchen.",
    ["error.token_revoked"]       =
      "Zugriff widerrufen \xe2\x80\x94 bitte den API-Key in MoneyMoney neu eintragen.",
    ["credential.api_key.label"]  = "API-Key",
    -- Optional update check (opt-in since v1.0.2). The credential field's text
    -- is a literal in webbanking_header.lua, which runs before this module.
    ["update.available"]          = "Update verf\xc3\xbcgbar: %s (installiert: %s) \xe2\x80\x94 %s",
    ["update.available_nolink"]   =
      "Update verf\xc3\xbcgbar: %s (installiert: %s) \xe2\x80\x94 siehe GitHub-Releases der Extension.",
    ["update.up_to_date"]         = "Die Extension ist aktuell (Version %s)",
  },
  en = {
    ["account.name"]              = "PayPal POS — %s",
    ["transaction.name.sale"]     = "Card payment",
    ["account.purpose.gross"]         = "Gross: %s €",
    ["account.purpose.vat"]           = "VAT: %s €",
    ["account.purpose.tip"]           = "Tip: %s €",
    ["account.purpose.net"]           = "Net: %s €",
    ["account.purpose.refund_for"]    = "Refund for receipt #%s",
    ["account.purpose.receipt_number"]= "Receipt #%s",
    ["account.name.card_payment"]     = "Card payment",
    -- Plan 04-02: fee / payout names + fee purpose templates
    ["account.name.fee"]                              = "Fee",
    ["account.name.fee_aggregate"]                    = "PayPal POS Transaction Fees",
    ["account.name.payout"]                           = "Payout to Bank Account",
    ["account.purpose.fee_label"]                     = "Fee",
    ["account.purpose.fee_for_receipt"]               = "Fee for receipt #%s",
    ["account.purpose.fee_aggregate"]                 =
      "Daily aggregate \xe2\x80\x94 %d individual fees \xe2\x80\x94 per-sale linkage unavailable",
    -- Plan 04-02: payment-method labels (English fallback)
    ["account.purpose.payment_method.kontaktlos"]     = "contactless",
    ["account.purpose.payment_method.chip"]           = "Chip",
    ["account.purpose.payment_method.swipe"]          = "Magstripe",
    ["account.purpose.payment_method.ecommerce"]      = "Online",
    ["account.purpose.payment_method.manual"]         = "Manual",
    ["account.purpose.payment_method.unknown"]        = "unknown",
    ["error.invalid_grant"]       = "Login failed: API key was rejected \xe2\x80\x94 please check it in MoneyMoney.",
    ["error.network"]             = "Network error (HTTP %s)",
    ["error.no_response"]       =
      "No usable response from PayPal POS \xe2\x80\x94"
      .. " please try again later or check your internet connection.",
    ["error.unexpected_response"] =
      "Unexpected response from PayPal POS \xe2\x80\x94 please try again later.",
    ["error.too_many_pages"]      =
      "Fetch aborted \xe2\x80\x94 PayPal POS returned more pages than the extension"
      .. " processes in one run.",
    ["error.account_missing"]     =
      "The account data is incomplete \xe2\x80\x94 please set up the account again in MoneyMoney.",
    ["error.other_merchant"]      =
      "The stored API key belongs to a different merchant \xe2\x80\x94"
      .. " please enter the matching API key or set up the account again.",
    ["error.rate_limit"]          = "Rate limit reached — please try again later.",
    ["error.session_expired"]     =
      "Session expired \xe2\x80\x94 please run the refresh again.",
    -- Plan 05-02: Phase-5 resilience error strings (English fallback parity, I18N-02)
    ["error.server_busy"]         =
      "PayPal POS server unavailable \xe2\x80\x94 please try again later.",
    ["error.token_revoked"]       =
      "Access revoked \xe2\x80\x94 please re-enter the API key in MoneyMoney.",
    ["credential.api_key.label"]  = "API key",
    -- Optional update check (opt-in since v1.0.2). The credential field's text
    -- is a literal in webbanking_header.lua, which runs before this module.
    ["update.available"]          = "Update available: %s (installed: %s) \xe2\x80\x94 %s",
    ["update.available_nolink"]   =
      "Update available: %s (installed: %s) \xe2\x80\x94 see the extension's GitHub releases.",
    ["update.up_to_date"]         = "Extension is up to date (version %s)",
  },
}

local LOCALE = "de"

-- M_i18n.t(key, ...): look up the key in the active locale, fall back to "en",
-- then fall back to the key literal. When varargs are present, apply string.format.
M_i18n.t = function(key, ...)
  local template = (STRINGS[LOCALE] and STRINGS[LOCALE][key])
               or STRINGS.en[key]
               or key
  if select("#", ...) > 0 then
    return string.format(template, ...)
  end
  return template
end

-- Read-only markers exposed for tests (T06 asserts these).
M_i18n._locale  = LOCALE
M_i18n._strings = STRINGS
