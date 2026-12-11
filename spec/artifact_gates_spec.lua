-- spec/artifact_gates_spec.lua
-- Issue #111 (MM-C-09, MM-CI-06, MM-CI-08, MM-CI-10): the source and artifact
-- gates must run on lexer output (comments removed, string literals replaced
-- by a placeholder) and match identifiers / exact hosts instead of grepping
-- raw text. Every bypass shape from the issue is fed to the gate and must be
-- rejected; the real source tree, artifact and workflows must pass.

local strip_mod_path    = "tools/lua_strip.lua"
local check_mod_path    = "tools/check_artifact.lua"

local function read_file(path)
  local f = assert(io.open(path, "rb"))
  local content = f:read("*a")
  f:close()
  return content
end

local function write_file(path, content)
  local f = assert(io.open(path, "wb"))
  f:write(content)
  f:close()
end

local function messages(findings)
  local out = {}
  for _, f in ipairs(findings) do out[#out + 1] = f.msg end
  return table.concat(out, "\n")
end

-- ---------------------------------------------------------------------------
-- Lexer
-- ---------------------------------------------------------------------------

describe("tools/lua_strip.lua", function()
  local lex

  setup(function() lex = dofile(strip_mod_path) end)

  local function code_of(src)
    local code, strings, comments = lex.strip(src)
    return code, strings, comments
  end

  it("removes line comments but keeps the newline", function()
    local code = code_of("local a = 1 -- require(\"x\")\nlocal b = 2\n")
    assert.is_nil(code:find("require", 1, true))
    assert.is_truthy(code:find("local b = 2", 1, true))
    assert.are.equal(2, select(2, code:gsub("\n", "")))
  end)

  it("removes block comments and keeps code after the closing bracket", function()
    local code = code_of("--[[ io.open ]] local x = require\n")
    assert.is_nil(code:find("io.open", 1, true))
    assert.is_truthy(code:find("require", 1, true))
  end)

  it("handles leveled block comments and ignores a shorter closer inside", function()
    local code = code_of("--[==[ a ]] b ]=] c ]==] local keep = 1\n")
    assert.is_nil(code:find(" c ", 1, true))
    assert.is_truthy(code:find("local keep = 1", 1, true))
  end)

  it("keeps line numbers stable across multi-line comments", function()
    local code = code_of("--[[\n\n]] local x\n")
    assert.are.equal(3, select(2, code:gsub("\n", "")))
    assert.is_truthy(code:match("\n\n[^\n]*local x\n$"))
  end)

  it("does not treat --- [[ as a block comment opener", function()
    local code = code_of("---[[ not a block\nlocal live = 1\n")
    assert.is_truthy(code:find("local live = 1", 1, true))
  end)

  it("replaces short strings with a placeholder and reports their content", function()
    local code, strings = code_of('local u = "https://x.example" .. y\n')
    assert.is_nil(code:find("x.example", 1, true))
    assert.is_truthy(code:find("y", 1, true))
    assert.are.equal(1, #strings)
    assert.are.equal("https://x.example", strings[1].value)
    assert.are.equal(1, strings[1].line)
  end)

  it("handles escaped quotes and backslashes without ending the string early", function()
    local _, strings = code_of([[local s = "a\"b\\" local t = 'c\'d']] .. "\n")
    assert.are.equal(2, #strings)
    assert.are.equal('a"b\\', strings[1].value)
    assert.are.equal("c'd", strings[2].value)
  end)

  it("decodes \\ddd, \\x, \\z and \\u escapes", function()
    local _, strings = code_of([[local s = "h\116\x74p\z
        :\u{2F}/"]] .. "\n")
    assert.are.equal("http://", strings[1].value)
  end)

  it("keeps -- inside strings out of the comment path", function()
    local code, strings = code_of('local s = "a -- b" local live = require\n')
    assert.are.equal("a -- b", strings[1].value)
    assert.is_truthy(code:find("require", 1, true))
  end)

  it("keeps quotes inside comments out of the string path", function()
    local code, strings = code_of("-- it's a \"comment\nlocal live = require\n")
    assert.are.equal(0, #strings)
    assert.is_truthy(code:find("require", 1, true))
  end)

  it("handles long strings, leveled long strings and a skipped first newline", function()
    local code, strings = code_of("local a = [[\nline1\nline2]] local b = [==[x]]y]==]\n")
    assert.are.equal("line1\nline2", strings[1].value)
    assert.are.equal("x]]y", strings[2].value)
    assert.is_nil(code:find("line1", 1, true))
  end)

  it("does not mistake an index expression for a long string", function()
    local code, strings = code_of("local v = t[ t[1] ]\n")
    assert.are.equal(0, #strings)
    assert.is_truthy(code:find("t[ t[1] ]", 1, true))
  end)

  it("reports the comment text with its line", function()
    local _, _, comments = code_of("local a\nlocal b -- D-79-allowed: x\n")
    assert.are.equal(1, #comments)
    assert.are.equal(2, comments[1].line)
    assert.is_truthy(comments[1].text:find("D-79-allowed", 1, true))
  end)

  it("returns nil + message for unterminated constructs", function()
    assert.is_nil((lex.strip('local s = "abc\n')))
    assert.is_nil((lex.strip("local s = [[abc")))
    assert.is_nil((lex.strip("--[[ abc")))
    assert.is_nil((lex.strip('local s = "\\q"')))
    assert.is_nil((lex.strip('local s = "\\400"')))
    assert.is_nil((lex.strip('local s = "\\xZZ"')))
  end)

  it("identifiers() skips member names but not concatenation operands", function()
    local code = lex.strip("a.load(1) b:load() c ..load(2) d . load\n")
    local seen = {}
    for _, id in ipairs(lex.identifiers(code)) do
      if id.name == "load" then seen[#seen + 1] = id.indexed end
    end
    assert.are.same({ true, true, false, true }, seen)
  end)
end)

-- ---------------------------------------------------------------------------
-- Artifact gates
-- ---------------------------------------------------------------------------

describe("tools/check_artifact.lua", function()
  local gates

  setup(function() gates = dofile(check_mod_path) end)

  -- Egress ------------------------------------------------------------------
  describe("egress gate (MM-CI-08)", function()
    local function bad(src, why)
      local findings = gates.check_egress(src)
      assert.is_true(#findings > 0, "expected the egress gate to reject: " .. why)
    end

    local function good(src, why)
      local findings = gates.check_egress(src)
      assert.are.equal(0, #findings, "unexpected finding for " .. why .. ": " .. messages(findings))
    end

    it("accepts the three API hosts and api.github.com", function()
      good('local a = "https://oauth.zettle.com/token"', "oauth")
      good('local a = "https://purchase.izettle.com/purchases/v2?x=1"', "purchase")
      good('local a = "https://finance.izettle.com:443/v2/x"', "finance with port")
      good('local a = "https://api.github.com/repos/o/r"', "github api")
      good('local a = "purchase.izettle.com"', "bare allowed host")
    end)

    it("rejects an allowed host that only appears in the query", function()
      bad('local u = "https://evil.example/?u=oauth.zettle.com"', "host in query")
    end)

    it("rejects an allowed host used as a label prefix of another domain", function()
      bad('local u = "https://oauth.zettle.com.evil.io/"', "suffix domain")
    end)

    it("rejects userinfo tricks", function()
      bad('local u = "https://oauth.zettle.com@evil.io/"', "userinfo")
    end)

    it("rejects a scheme-only literal used for concatenation", function()
      bad('local u = "https://" .. host', "https concat")
      bad('local u = "http://" .. host', "http concat")
    end)

    it("rejects a scheme-less host with a TLD outside the old 15-TLD list", function()
      bad('Connection():get("evil.ru/path")', ".ru")
      bad('local h = "exfil.example.xyz"', "multi label")
      bad('local h = "exfil.zettle.com.cn"', "allowed lookalike with cn")
    end)

    it("rejects a numeric IPv4 literal", function()
      bad('local h = "http://10.1.2.3/x"', "ipv4 with scheme")
      bad('local h = "10.1.2.3"', "ipv4 bare")
    end)

    it("decodes escapes before matching", function()
      bad([[local u = "https:\47\47evil.io/"]], "decimal escapes")
      bad([[local u = "\104ttps://evil.io"]], "escaped scheme")
    end)

    it("scans long strings", function()
      bad("local u = [[https://evil.io/x]]", "long string")
    end)

    it("ignores URLs in comments", function()
      good("-- see https://evil.example/docs\nlocal a = 1", "line comment")
      good("--[[ https://evil.example ]] local a = 1", "block comment")
    end)

    it("accepts the update-link pattern only as an exact literal", function()
      local exact = "^https://github%.com/yves%-vogl/moneymoney%-paypal%-pos%-extension/"
      good('local P = "' .. exact .. '"', "exact literal")
      bad('local P = "' .. exact .. 'evil"', "extended literal")
      bad('local P = "x' .. exact .. '"', "prefixed literal")
      bad('local P = "https://github.com/yves-vogl/moneymoney-paypal-pos-extension/"', "unescaped github")
      bad('local P = "https://github.com/"', "generic github")
    end)

    it("accepts the real update URL literal and rejects assembling it", function()
      good('M_update.LATEST_RELEASE_URL = "https://api.github.com/repos/yves-vogl/'
        .. 'moneymoney-paypal-pos-extension/releases/latest"', "full update url")
      bad('local u = "https://" .. "api.github.com" .. "/repos"', "assembled from parts")
      bad('M_update.API_HOST = "api.github.com"\n'
        .. 'local u = "https://" .. M_update.API_HOST', "no concatenation allowance")
    end)

    it("ignores dotted i18n key namespaces", function()
      good('M_i18n.t("account.purpose.net")', "i18n key")
      good('local k = "transaction.purpose.de"', "i18n key de")
    end)

    it("reports lexer errors as findings", function()
      bad('local u = "unterminated', "lex error")
    end)

    it("reports the line of the offending literal", function()
      local findings = gates.check_egress('local a = 1\nlocal u = "https://evil.io"\n')
      assert.are.equal(2, findings[1].line)
    end)
  end)

  -- D-79 --------------------------------------------------------------------
  describe("D-79 gate (MM-CI-10)", function()
    local function bad(src, why)
      local findings = gates.check_d79(src)
      assert.is_true(#findings > 0, "expected the D-79 gate to reject: " .. why)
    end

    local function good(src, why)
      local findings = gates.check_d79(src)
      assert.are.equal(0, #findings, "unexpected finding for " .. why .. ": " .. messages(findings))
    end

    it("rejects a print call", function() bad('print("x")', "plain") end)
    it("rejects a print call after a minus sign", function() bad("x - print(1)", "minus before print") end)
    it("rejects an alias with a trailing comment", function() bad("local p = print -- c", "alias + comment") end)
    it("rejects an alias in any position", function() bad("local t = { p = print, 1 }", "alias in table") end)
    it("rejects print reached through _G", function() bad("_G.print(1)", "_G.print") end)
    it("rejects io.write / io.stdout / io.stderr", function()
      bad('io.write("x")', "io.write")
      bad("local w = io.write", "alias io.write")
      bad("local o = io.stdout", "io.stdout")
      bad('io.stderr:write("x")', "io.stderr")
    end)

    it("ignores print inside comments and strings", function()
      good("-- print(1)\nlocal s = \"print(1)\"\nlocal l = [[io.write]]", "comments and strings")
      good("--[[ print(1) ]] local a = 1", "block comment")
    end)

    it("does not match identifiers that merely contain the word", function()
      good("local blueprint = 1; local print_x = 2; M_log.printer = 3", "substring")
    end)

    it("allows exactly one sentinel line", function()
      good('print("x") -- D-79-allowed: M_log emission point', "sentinel")
      bad('print("x") -- D-79-allowed\nprint("y") -- D-79-allowed', "two sentinel prints")
      bad('print("x") -- D-79-allowed\nprint("y")', "sentinel + plain print")
    end)

    it("requires the sentinel to be in a comment on the same line", function()
      bad('print("x") local s = "D-79-allowed"', "sentinel in string")
      bad('-- D-79-allowed\nprint("x")', "sentinel on previous line")
    end)

    it("reports lexer errors as findings", function() bad('local s = "abc', "lex error") end)
  end)

  -- SEC-06 ------------------------------------------------------------------
  describe("SEC-06 SHA pin gate (MM-CI-06)", function()
    local SHA = string.rep("a1", 20)

    local function wf(uses_line)
      return "jobs:\n  t:\n    steps:\n      - " .. uses_line .. "\n"
    end

    local function bad(uses_line, why)
      local findings = gates.check_workflow(wf(uses_line), "x.yml")
      assert.is_true(#findings > 0, "expected the pin gate to reject: " .. why)
    end

    local function good(uses_line, why)
      local findings = gates.check_workflow(wf(uses_line), "x.yml")
      assert.are.equal(0, #findings, "unexpected finding for " .. why .. ": " .. messages(findings))
    end

    it("accepts a 40-hex pin with and without a trailing comment", function()
      good("uses: actions/checkout@" .. SHA, "bare pin")
      good("uses: actions/checkout@" .. SHA .. " # v4.1.0", "pin + comment")
      good("uses: github/codeql-action/analyze@" .. SHA .. "   # v3", "subpath pin")
    end)

    it("accepts local actions", function()
      good("uses: ./.github/actions/foo", "local action")
    end)

    it("rejects digit-leading refs", function() bad("uses: foo/bar@1234567", "digit ref") end)
    it("rejects docker refs", function()
      bad("uses: docker://alpine:3", "docker tag")
      bad("uses: docker://alpine@sha256:" .. string.rep("a", 64), "docker digest")
    end)
    it("rejects a SHA that only appears in the trailing comment", function()
      bad("uses: foo/bar@v4 # " .. SHA, "sha in comment")
    end)
    it("rejects floating refs", function()
      bad("uses: foo/bar@v4", "tag")
      bad("uses: foo/bar@main", "branch")
      bad("uses: foo/bar", "no ref")
    end)
    it("rejects uppercase hex, short and long SHAs", function()
      bad("uses: foo/bar@" .. SHA:upper(), "uppercase")
      bad("uses: foo/bar@" .. SHA:sub(1, 39), "39 chars")
      bad("uses: foo/bar@" .. SHA .. "a", "41 chars")
    end)
    it("rejects junk glued to the SHA", function()
      bad("uses: foo/bar@" .. SHA .. "#c", "hash without space")
      bad("uses: foo/bar@" .. SHA .. " extra", "trailing token")
    end)
    it("rejects quoted and empty values", function()
      bad('uses: "foo/bar@' .. SHA .. '"', "quoted")
      bad("uses:", "empty")
    end)
    it("rejects flow-style mappings", function()
      local findings = gates.check_workflow(
        "steps:\n  - { name: x, uses: foo/bar@v4 }\n", "x.yml")
      assert.is_true(#findings > 0)
    end)
    it("matches a top-level (reusable workflow) uses key as well", function()
      local findings = gates.check_workflow("jobs:\n  a:\n    uses: o/r/.github/workflows/w.yml@v1\n", "x.yml")
      assert.is_true(#findings > 0)
    end)
    it("ignores commented-out uses lines", function()
      local findings = gates.check_workflow("# uses: foo/bar@v4\nname: x\n", "x.yml")
      assert.are.equal(0, #findings)
    end)
    it("tolerates CRLF line endings", function()
      local findings = gates.check_workflow("steps:\r\n  - uses: a/b@" .. SHA .. " # v1\r\n", "x.yml")
      assert.are.equal(0, #findings)
    end)
    it("reports file and line", function()
      local findings = gates.check_workflow(wf("uses: foo/bar@v4"), "w.yml")
      assert.are.equal("w.yml", findings[1].file)
      assert.are.equal(4, findings[1].line)
    end)
  end)

  -- CLI ---------------------------------------------------------------------
  describe("CLI", function()
    local tmp

    before_each(function() tmp = os.tmpname() end)
    after_each(function() os.remove(tmp) end)

    local function run(args)
      local h = io.popen("lua tools/check_artifact.lua " .. args .. " 2>&1; echo __EXIT__:$?")
      local raw = h:read("*a")
      h:close()
      return raw, tonumber(raw:match("__EXIT__:(%d+)"))
    end

    it("exits 0 for a clean artifact and 1 for a violating one", function()
      write_file(tmp, 'local a = "https://oauth.zettle.com/token"\n')
      local _, code_ok = run(tmp)
      assert.are.equal(0, code_ok)
      write_file(tmp, 'local a = "https://evil.io/"\nprint(1)\n')
      local out, code_bad = run(tmp)
      assert.are.equal(1, code_bad)
      assert.is_truthy(out:find("FAIL", 1, true))
    end)

    it("--egress and --d79 run only their own gate", function()
      write_file(tmp, 'local a = "https://evil.io/"\n')
      local _, egress_code = run("--egress " .. tmp)
      local _, d79_code = run("--d79 " .. tmp)
      assert.are.equal(1, egress_code)
      assert.are.equal(0, d79_code)
      write_file(tmp, "print(1)\n")
      local _, egress_code2 = run("--egress " .. tmp)
      local _, d79_code2 = run("--d79 " .. tmp)
      assert.are.equal(0, egress_code2)
      assert.are.equal(1, d79_code2)
    end)

    it("--workflows exits 1 on an unpinned ref", function()
      write_file(tmp, "steps:\n  - uses: foo/bar@v4\n")
      local _, code = run("--workflows " .. tmp)
      assert.are.equal(1, code)
    end)

    it("exits 2 on usage errors and unreadable files", function()
      local _, code = run("")
      assert.are.equal(2, code)
      local _, code2 = run("/nonexistent/file.lua")
      assert.are.equal(2, code2)
      local _, code3 = run("--egress")
      assert.are.equal(2, code3)
      local _, code4 = run("--bogus " .. tmp)
      assert.are.equal(2, code4)
      local _, code5 = run("--workflows")
      assert.are.equal(2, code5)
    end)
  end)

  -- Real tree ---------------------------------------------------------------
  describe("real repository", function()
    local out_path

    setup(function()
      out_path = os.tmpname()
      local ok = os.execute("BUILD_OUT_PATH=" .. out_path .. " lua tools/build.lua >/dev/null 2>&1")
      assert.is_truthy(ok, "the real src/ tree must pass the build gates")
    end)

    teardown(function()
      os.remove(out_path)
      os.remove(out_path .. ".tmp")
    end)

    it("the built artifact passes the egress gate", function()
      local findings = gates.check_egress(read_file(out_path))
      assert.are.equal(0, #findings, messages(findings))
    end)

    it("the built artifact passes the D-79 gate", function()
      local findings = gates.check_d79(read_file(out_path))
      assert.are.equal(0, #findings, messages(findings))
    end)

    it("the shipped workflows pass the SHA-pin gate", function()
      local h = io.popen("ls .github/workflows/*.yml")
      local checked = 0
      for path in h:lines() do
        local findings = gates.check_workflow(read_file(path), path)
        assert.are.equal(0, #findings, path .. ": " .. messages(findings))
        checked = checked + 1
      end
      h:close()
      assert.is_true(checked > 0)
    end)
  end)
end)

-- ---------------------------------------------------------------------------
-- luacheck restricted std for src/** (primary H8 gate)
-- ---------------------------------------------------------------------------

describe(".luacheckrc mm_sandbox std for src/**", function()
  local probe = "src/_luacheck_probe.lua"
  local luacheck_available

  setup(function()
    luacheck_available = os.execute("luacheck --version >/dev/null 2>&1") == true
  end)

  after_each(function() os.remove(probe) end)

  local function lint(src)
    write_file(probe, src)
    local h = io.popen("luacheck --no-cache --codes " .. probe .. " 2>&1; echo __EXIT__:$?")
    local raw = h:read("*a")
    h:close()
    return raw, tonumber(raw:match("__EXIT__:(%d+)"))
  end

  -- Each snippet is a pure expression statement (`return ...`) so no unrelated
  -- luacheck warning (unused variable) can make the assertion pass by accident.
  local banned = {
    'return os.execute("x")', 'return os.remove("x")', 'return os.getenv("HOME")',
    'return os.exit()', 'return io.open("x")', 'return io.read()',
    'return require("x")', 'return require "x"', 'return load("return 1")',
    'return loadstring("x")', 'return dofile("x")', 'return loadfile("x")',
    'return _G', 'return debug.getinfo(1)', 'return package.loaded',
  }

  for _, snippet in ipairs(banned) do
    it("flags " .. snippet, function()
      if not luacheck_available then return pending("luacheck not installed") end
      local out, code = lint(snippet .. "\n")
      assert.is_truthy(code ~= 0, "luacheck should reject: " .. snippet .. "\n" .. out)
    end)
  end

  it("allows what src actually uses", function()
    if not luacheck_available then return pending("luacheck not installed") end
    local out, code = lint("local t = os.time() + #os.date('%Y') + math.floor(1.5) + #string.format('%d', 1)\n"
      .. "table.sort({})\n"
      .. "assert(type(tostring(tonumber('1'))) == 'string')\n"
      .. "local ok = pcall(error, 'x')\n"
      .. "return t, ok, next({}), select('#'), ipairs({}), pairs({}), math.huge\n")
    assert.are.equal(0, code, out)
  end)

  it("flags print outside src/log.lua", function()
    if not luacheck_available then return pending("luacheck not installed") end
    local _, code = lint("print('x')\n")
    assert.is_truthy(code ~= 0)
  end)
end)
