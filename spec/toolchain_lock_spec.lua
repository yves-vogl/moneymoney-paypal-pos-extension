-- spec/toolchain_lock_spec.lua
-- MM-CI-09 — the dev toolchain is pinned transitively, not just directly.
--
-- Why this spec exists
-- --------------------
-- The dev rockspec pins busted, luacheck, luacov and dkjson with `==`, but
-- `luarocks install --only-deps` resolves THEIR dependencies (penlight,
-- luassert, say, ...) to whatever is newest at job start. luarocks.lock,
-- generated with `luarocks install --only-deps --pin <rockspec>`, freezes the
-- whole tree; CI picks it up from the working directory without a flag.
--
-- This spec guards the lock against the ways it silently rots:
--   1. it goes missing or stops loading,
--   2. a direct pin is bumped in the rockspec without regenerating the lock,
--   3. an entry degrades to a range or a bare name instead of an exact
--      <version>-<revision>,
--   4. the transitive rocks of busted/luacheck/luacov disappear from it,
--   5. the freshness audit stops looking at the lock.
--
-- Implementation note: the workflow is read with plain Lua patterns rather
-- than a YAML parser, matching spec/setup_branch_protection_checks_spec.lua,
-- so the spec needs no yaml rock. Paths are relative to the repo root, which
-- is where busted runs.

local ROCKSPEC = "moneymoney-paypal-pos-extension-dev-1.rockspec"
local LOCKFILE = "luarocks.lock"
local AUDIT    = ".github/workflows/lua-toolchain-audit.yml"

local function read_file(path)
  local f = assert(io.open(path, "rb"), "MM-CI-09: cannot open " .. path)
  local content = f:read("*a")
  f:close()
  return content
end

-- The rockspec and the lock are both plain Lua chunks; load them with an
-- empty environment, exactly like the audit workflow does.
local function load_lock()
  local chunk, err = loadfile(LOCKFILE, "t", {})
  assert(chunk, "MM-CI-09: " .. LOCKFILE .. " does not load: " .. tostring(err))
  return chunk()
end

-- name -> version for every `name == version` entry in the rockspec.
local function rockspec_pins()
  local env = {}
  local chunk = assert(loadfile(ROCKSPEC, "t", env))
  chunk()
  local pins = {}
  for _, dep in ipairs(env.dependencies or {}) do
    local name, version = dep:match("^(%S+)%s*==%s*(%S+)$")
    if name then pins[name] = version end
  end
  return pins
end

-- Transitive rocks of busted 2.3.0, luacheck 1.2.0 and luacov 0.17.0 as
-- resolved when the lock was generated (LuaRocks --pin on a fresh tree).
local TRANSITIVE = {
  "penlight", "luassert", "say", "lua_cliargs", "luafilesystem", "luasystem",
  "lua-term", "mediator_lua", "argparse", "datafile",
}

-- Lines of the `push:` `paths:` list in the workflow's `on:` block.
local function push_paths(content)
  local paths = {}
  local in_push, in_paths = false, false
  for line in content:gmatch("[^\n]+") do
    if not line:match("^%s*#") then
      if line:match("^%S") then
        -- Any new top-level key ends the `on:` block.
        in_push, in_paths = false, false
      end
      if line:match("^  push:") then
        in_push, in_paths = true, false
      elseif in_push and line:match("^    paths:") then
        in_paths = true
      elseif in_push and line:match("^  %S") then
        in_push, in_paths = false, false
      elseif in_push and in_paths then
        local p = line:match('^%s+%-%s+"?([^"%s]+)"?')
        if p then paths[#paths + 1] = p end
      end
    end
  end
  return paths
end

-- Body of the step whose `- name:` line contains `needle`, up to the next step.
local function step_body(content, needle)
  local body, found = {}, false
  for line in content:gmatch("[^\n]*") do
    local step_name = line:match("^      %- name:%s*(.+)$")
    if step_name then
      if found then break end
      found = step_name:find(needle, 1, true) ~= nil
    end
    if found then body[#body + 1] = line end
  end
  return table.concat(body, "\n")
end

-- ---------------------------------------------------------------------------
describe("MM-CI-09: luarocks.lock pins the transitive Lua toolchain", function()

  it("luarocks.lock exists and loads as a dependencies table", function()
    local lock = load_lock()
    assert.is_table(lock)
    assert.is_table(lock.dependencies,
      "MM-CI-09: " .. LOCKFILE .. " has no `dependencies` table")
    assert.is_true(next(lock.dependencies) ~= nil,
      "MM-CI-09: " .. LOCKFILE .. " has no entries")
  end)

  it("locks exactly the rockspec's four direct pins at their pinned versions", function()
    local pins = rockspec_pins()
    local lock = load_lock().dependencies

    local names = {}
    for name in pairs(pins) do names[#names + 1] = name end
    table.sort(names)
    assert.are.same({ "busted", "dkjson", "luacheck", "luacov" }, names)

    for _, name in ipairs(names) do
      assert.are.equal(pins[name], lock[name],
        "MM-CI-09: " .. name .. " is pinned " .. pins[name] .. " in " .. ROCKSPEC ..
        " but locked as " .. tostring(lock[name]) .. ". Regenerate " .. LOCKFILE ..
        " (see 'Bumping a pin' in the rockspec header).")
    end
  end)

  it("records every entry as an exact <version>-<revision> string", function()
    local lock = load_lock().dependencies
    for name, version in pairs(lock) do
      assert.is_string(version, "MM-CI-09: " .. name .. " has a non-string version")
      assert.is_truthy(version:match("^%d+[%w%.]*%-%d+$"),
        "MM-CI-09: " .. name .. " is locked as '" .. tostring(version) ..
        "', expected an exact <version>-<revision> such as 1.15.0-1")
    end
  end)

  it("includes the known transitive rocks of busted, luacheck and luacov", function()
    local lock = load_lock().dependencies
    for _, name in ipairs(TRANSITIVE) do
      assert.is_truthy(lock[name],
        "MM-CI-09: transitive rock '" .. name .. "' is missing from " .. LOCKFILE ..
        "; the lock was not generated with --only-deps --pin on a fresh tree.")
    end
  end)

  it("has no `lua` interpreter pseudo-rock entry", function()
    -- Regression guard. LuaRocks 3.8.0 writes `lua = "5.4-1"` into the lock;
    -- LuaRocks 3.13.0 (CI) then fails the install at the root rock with:
    --   moneymoney-paypal-pos-extension dev-1 is pinned to lua 5.4-1 (not installed)
    --   Error: Could not satisfy dependency lua 5.4-1: Rock lua 5.4-1 is
    --   already provided by VM or via 'rocks_provided' in the config file.
    -- Delete that line after regenerating the lock.
    local lock = load_lock().dependencies
    assert.is_nil(lock.lua,
      "MM-CI-09: " .. LOCKFILE .. " pins the interpreter as lua = " ..
      tostring(lock.lua) .. "; remove that entry, LuaRocks 3.13.0 rejects it.")
  end)

  it("is documented in the rockspec header together with the regenerate step", function()
    local header = read_file(ROCKSPEC)
    assert.is_truthy(header:find(LOCKFILE, 1, true),
      "MM-CI-09: " .. ROCKSPEC .. " does not mention " .. LOCKFILE)
    assert.is_truthy(header:find("--pin", 1, true),
      "MM-CI-09: " .. ROCKSPEC .. " does not document `luarocks install --pin`")
  end)

end)

describe("MM-CI-09: the toolchain audit workflow covers luarocks.lock", function()

  it("re-runs on a push that touches luarocks.lock", function()
    local paths = push_paths(read_file(AUDIT))
    assert.is_true(#paths >= 1,
      "MM-CI-09: could not parse any push.paths entries from " .. AUDIT)
    local found = false
    for _, p in ipairs(paths) do
      if p == LOCKFILE then found = true end
    end
    assert.is_true(found,
      "MM-CI-09: " .. AUDIT .. " push.paths does not list " .. LOCKFILE)
  end)

  it("reads luarocks.lock in its audit step", function()
    local body = step_body(read_file(AUDIT), "luarocks.org")
    assert.is_truthy(body ~= "" and body,
      "MM-CI-09: no audit step comparing against luarocks.org found in " .. AUDIT)
    assert.is_truthy(body:find(LOCKFILE, 1, true),
      "MM-CI-09: the audit step in " .. AUDIT .. " does not reference " .. LOCKFILE)
    assert.is_truthy(body:find("transitive", 1, true),
      "MM-CI-09: the audit step does not distinguish transitive from direct rocks")
  end)

end)
