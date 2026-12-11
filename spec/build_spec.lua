-- spec/build_spec.lua
-- Tests for the tools/build.lua amalgamator.
-- Coverage: BUILD-01, BUILD-02, SEC-04, H8
--
-- Negative-gate design (tests 3-5):
--   For each gate, we:
--     1. Write a temporary source file under src/ that trips the gate.
--     2. Append its module name to a copy of tools/manifest.txt (by temporarily
--        replacing the real manifest).
--     3. Run lua tools/build.lua; capture stdout+stderr+exit code.
--     4. Restore the original manifest before any assertion can fail.
--   The restore happens in after_each — even if the it() body errors — so the
--   working tree is always left clean.

-- luacheck: globals _manifest_backup _debug_probe _require_probe _execute_probe _gate_probe

local _manifest_path     = "tools/manifest.txt"
local _dist_path         = "dist/paypal-pos.lua"
local _tmp_path          = "dist/paypal-pos.lua.tmp"

-- Read the original manifest once at suite load time so after_each can restore it.
local _manifest_original
do
  local f = assert(io.open(_manifest_path, "r"), "cannot read " .. _manifest_path)
  _manifest_original = f:read("*a")
  f:close()
end

-- ---------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------

-- write_file(path, content): create or overwrite a file.
local function write_file(path, content)
  local f = assert(io.open(path, "wb"))
  f:write(content)
  f:close()
end

-- run_build(extra_args): run lua tools/build.lua, optionally with extra_args.
-- Returns: output (stdout+stderr combined), exit_ok (bool), exit_code (int).
local function run_build(extra_args)
  local cmd = "lua tools/build.lua" .. (extra_args or "") .. " 2>&1; echo __EXIT__:$?"
  local handle = io.popen(cmd, "r")
  local raw = handle:read("*a")
  handle:close()
  local output    = raw:gsub("\n?__EXIT__:%d+\n?$", "")
  local exit_code = tonumber(raw:match("__EXIT__:(%d+)"))
  return output, exit_code == 0, exit_code
end

-- restore_manifest(): write back the saved original manifest content.
local function restore_manifest()
  write_file(_manifest_path, _manifest_original)
end

-- inject_probe(name, content): write src/<name>.lua with content and append
-- <name> to tools/manifest.txt.
local function inject_probe(name, content)
  write_file("src/" .. name .. ".lua", content)
  write_file(_manifest_path, _manifest_original .. name .. "\n")
end

-- remove_probe(name): remove src/<name>.lua (ignore errors if already gone).
local function remove_probe(name)
  os.remove("src/" .. name .. ".lua")
end

-- ---------------------------------------------------------------------------
-- Suite
-- ---------------------------------------------------------------------------

describe("tools/build.lua", function()

  before_each(function()
    -- Remove any stale output so tests start from a clean slate.
    os.remove(_dist_path)
    os.remove(_tmp_path)
  end)

  after_each(function()
    -- Always restore the original manifest; remove any probe source files.
    restore_manifest()
    remove_probe("_debug_probe")
    remove_probe("_require_probe")
    remove_probe("_execute_probe")
    remove_probe("_gate_probe")
    os.remove(_tmp_path)
  end)

  -- [BUILD-01] ---------------------------------------------------------------
  it("produces dist/paypal-pos.lua", function()
    local _, ok = run_build("")
    assert.is_true(ok, "build should exit 0")
    local f = io.open(_dist_path, "rb")
    assert.is_not_nil(f, "dist/paypal-pos.lua should exist after build")
    if f then f:close() end
  end)

  -- [BUILD-02] ---------------------------------------------------------------
  it("--verify confirms byte-identical second build", function()
    local output, ok = run_build(" --verify")
    assert.is_true(ok, "--verify should exit 0 (output: " .. tostring(output) .. ")")
    assert.is_truthy(output:find("OK: reproducible"),
      "--verify stdout should contain 'OK: reproducible' (got: " .. tostring(output) .. ")")
  end)

  -- [SEC-04] negative gate ---------------------------------------------------
  it("aborts when DEBUG = true exists outside a comment", function()
    inject_probe("_debug_probe", "DEBUG = true\n")

    local output, ok = run_build("")
    assert.is_false(ok, "build should fail when DEBUG = true is in a source file")
    assert.is_truthy(output:find("DEBUG = true"),
      "stderr should mention 'DEBUG = true' (got: " .. tostring(output) .. ")")
  end)

  -- [H8] banned call: require ------------------------------------------------
  it("aborts when a source calls require()", function()
    inject_probe("_require_probe", 'local x = require("dkjson")\n')

    local output, ok = run_build("")
    assert.is_false(ok, "build should fail when a source calls require()")
    assert.is_truthy(output:find("require", 1, true),
      "stderr should mention require (got: " .. tostring(output) .. ")")
  end)

  -- [H8] banned call: os.execute ---------------------------------------------
  it("aborts when a source calls os.execute()", function()
    inject_probe("_execute_probe", 'os.execute("ls")\n')

    local output, ok = run_build("")
    assert.is_false(ok, "build should fail when a source calls os.execute()")
    assert.is_truthy(output:find("os.execute", 1, true),
      "stderr should mention os.execute (got: " .. tostring(output) .. ")")
  end)

  -- [SEC-04] positive case ---------------------------------------------------
  it("artifact contains DEBUG = false", function()
    local _, ok = run_build("")
    assert.is_true(ok, "build should succeed")

    local f = assert(io.open(_dist_path, "r"), "dist/paypal-pos.lua should exist")
    local content = f:read("*a")
    f:close()

    assert.is_truthy(content:find("DEBUG = false"),
      "dist/paypal-pos.lua should contain 'DEBUG = false'")
  end)

  -- [H8 / MM-C-09] equivalent constructs -------------------------------------
  -- The gate runs on lexer output and matches identifiers, so every shape
  -- below that reaches a banned global must abort the build, while the same
  -- text inside comments and strings must not.
  local bypass_shapes = {
    { "string-call require",        'local x = require"x"\n' },
    { "long-string-call require",   "local x = require [[x]]\n" },
    { "require alias",              "local r = require\n" },
    { "_G index require",           'local r = _G["require"]\n' },
    { "_G field io",                "local i = _G.io\n" },
    { "_ENV identifier",            "local e = _ENV\n" },
    { "_ENV index",                 'local r = _ENV["require"]\n' },
    { "load",                       'local f = load("return 1")\n' },
    { "loadstring",                 'local f = loadstring("return 1")\n' },
    { "dofile",                     'dofile("x.lua")\n' },
    { "loadfile",                   'loadfile("x.lua")\n' },
    { "getfenv",                    "local e = getfenv(1)\n" },
    { "setfenv",                    "setfenv(1, {})\n" },
    { "io.read",                    "local l = io.read()\n" },
    { "io.open",                    'local f = io.open("x")\n' },
    { "io alias",                   "local i = io\n" },
    { "os.remove",                  'os.remove("x")\n' },
    { "os.getenv",                  'local h = os.getenv("HOME")\n' },
    { "os.exit",                    "os.exit(1)\n" },
    { "os alias",                   "local o = os\n" },
    { "os bracket",                 'local x = os["execute"]\n' },
    { "debug",                      "local d = debug.getinfo(1)\n" },
    { "package",                    "local p = package.loaded\n" },
    { "code after block comment",   "--[[ harmless ]] local x = require(\"x\")\n" },
    { "code after leveled comment", "--[==[ ]] ]==] os.execute('x')\n" },
    { "concat operand",             'local x = "a"..load("b")\n' },
    { "quote in comment before code", "-- it's\nlocal x = require\n" },
    { "DEBUG after block comment",  "--[[ c ]] DEBUG = true\n" },
    { "DEBUG on split line",        "DEBUG =\n  true\n" },
  }

  for _, shape in ipairs(bypass_shapes) do
    it("aborts on bypass shape: " .. shape[1], function()
      inject_probe("_gate_probe", shape[2])
      local output, ok = run_build("")
      assert.is_false(ok, "build must reject: " .. shape[2])
      assert.is_truthy(output:find("BUILD ERROR", 1, true),
        "expected BUILD ERROR (got: " .. tostring(output) .. ")")
      assert.is_truthy(output:find("_gate_probe.lua:", 1, true),
        "expected file:line in the message (got: " .. tostring(output) .. ")")
    end)
  end

  local harmless_shapes = {
    { "line comment",          '-- require("x") io.open os.execute DEBUG = true\n' },
    { "block comment",         "--[[ require(\"x\")\nio.open(\"y\") ]]\nlocal ok = 1\n" },
    { "string literal",        'local s = "require(\\"x\\") os.execute DEBUG = true"\n' },
    { "long string literal",   "local s = [[ require 'x' io.open _G ]]\n" },
    { "-- inside string",      'local s = "a -- b"\nlocal t = 1\n' },
    { "quote in comment",      "-- it's \"quoted\nlocal ok = 1\n" },
    { "member names",          "local t = {}\nt.load = 1\nt.require = 2\nlocal v = t:debug()\n" },
    { "allowed os members",    "local n = os.time() + #os.date('%Y')\n" },
    { "DEBUG compare",         "local v = DEBUG == true\n" },
  }

  for _, shape in ipairs(harmless_shapes) do
    it("accepts harmless shape: " .. shape[1], function()
      inject_probe("_gate_probe", shape[2])
      local output, ok = run_build("")
      assert.is_true(ok, "build must accept: " .. shape[2] .. " (got: " .. tostring(output) .. ")")
    end)
  end

end)
