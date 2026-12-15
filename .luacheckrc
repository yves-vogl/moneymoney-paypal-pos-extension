-- .luacheckrc
std = "lua54+busted"
-- Warning 212 ("unused argument") is NOT ignored globally (MM-C-19). It is
-- suppressed only where the signature is dictated from outside:
--   * spec/**: mock/stub signatures that must mirror the real MoneyMoney API
--     (Connection:request, JSON methods, ...) and busted/luassert callbacks.
--   * tools/probe.lua: MoneyMoney sandbox-probe callbacks with fixed positional
--     signatures.
--   * src/entry.lua: the frozen MoneyMoney callback surface carries a scoped
--     inline `-- luacheck: ignore 431 212` on each signature line.
files["spec/**"] = { std = "lua54+busted", ignore = { "212" } }
files["tools/**"] = { std = "lua54" }
files["tools/probe.lua"] = { std = "lua54", ignore = { "212" } }

-- H8 sandbox gate (ADR-0003, issue #111): src/** runs inside the MoneyMoney
-- sandbox and may only touch what it actually uses. luacheck parses the real
-- grammar, so string-call syntax (require"x"), aliases (local r = require),
-- indirection (_G.io) and every other io.* / os.* member are reported as
-- undefined variables / fields (W113 / W143) without any regex guessing.
--   * os is restricted to os.time / os.date (ADR-0003 exception).
--   * io, debug, package, load, loadstring, dofile, loadfile, require, _G and
--     print are NOT in this std. print is re-added for src/log.lua only
--     (D-79 emission point), see the per-file override below.
-- luacheck reports reads of the global `_ENV` (W113) but not a
-- `local _ENV = ...` rebinding or an `_ENV` parameter; tools/build.lua's
-- check_source rejects the `_ENV` identifier at build time to cover those.
stds.mm_sandbox = {
  read_globals = {
    -- base library: only what src/ uses
    "assert", "error", "ipairs", "next", "pairs", "pcall", "select",
    "tonumber", "tostring", "type",
    string = { fields = { "format", "rep" } },
    table  = { fields = { "concat", "sort" } },
    math   = { fields = { "abs", "floor", "huge", "max", "min" } },
    os     = { fields = { "time", "date" } },
  },
}
files["src/**"] = { std = "mm_sandbox" }
-- D-79: the single raw print() lives in M_log's emission point.
files["src/log.lua"] = { std = "mm_sandbox", read_globals = { "print" } }

-- MoneyMoney built-in globals (read-only for luacheck)
read_globals = {
  "WebBanking", "Connection", "JSON", "HTML", "PDF",
  "MM",
  "ProtocolWebBanking", "ProtocolFinTS",
  "AccountTypeGiro", "AccountTypeSavings", "AccountTypeFixedTermDeposit",
  "AccountTypeLoan", "AccountTypeCreditCard", "AccountTypePortfolio",
  "AccountTypeOther",
  "LoginFailed",
}

-- Extension callbacks are top-level globals (written once by entry.lua).
-- LocalStorage is a writable kv table provided by MoneyMoney (D-23c dual-write contract).
globals = {
  "SupportsBank", "InitializeSession2", "ListAccounts",
  "RefreshAccount", "EndSession",
  "LocalStorage",
}

-- Module tables predeclared in webbanking_header.lua
globals[#globals+1] = "M_log"
globals[#globals+1] = "M_errors"
globals[#globals+1] = "M_i18n"
globals[#globals+1] = "M_model"
globals[#globals+1] = "M_http"
globals[#globals+1] = "M_auth"
globals[#globals+1] = "M_pagination"
globals[#globals+1] = "M_purchases"
globals[#globals+1] = "M_finance"
globals[#globals+1] = "M_mapping"
globals[#globals+1] = "M_update"
globals[#globals+1] = "DEBUG"
globals[#globals+1] = "VERSION_TAG"
-- __VERSION__ is the BUILD-03 placeholder token in src/webbanking_header.lua;
-- tools/build.lua gsubs it to a numeric literal before shipping. The raw
-- src/ file is therefore Lua-syntax-INVALID until built — that's intentional,
-- the file is never loaded directly. Registering as a global keeps luacheck
-- from flagging the unresolved-at-source token.
globals[#globals+1] = "__VERSION__"
-- D-83 Phase 7: __VERSION_TAG__ is a second BUILD-03-style placeholder
-- token, gsubbed to a quoted string literal by tools/build.lua. Same
-- pre-substitution-Lua-invalid story as __VERSION__.
globals[#globals+1] = "__VERSION_TAG__"


-- Exclude project-local LuaRocks tree (third-party code) and build output
exclude_files = { ".luarocks/", "lua_modules/", "dist/" }
