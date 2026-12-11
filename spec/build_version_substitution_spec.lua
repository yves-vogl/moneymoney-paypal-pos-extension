-- spec/build_version_substitution_spec.lua
-- BUILD-03 verification (D-73) — tools/build.lua substitutes the literal
-- `__VERSION__` token inside src/webbanking_header.lua's `WebBanking{...}`
-- block with a Lua-numeric version derived from $GITHUB_REF_NAME (CI),
-- `git describe --tags --exact-match` (local), or `dev-<short-sha>` fallback.
--
-- Test matrix (per 06-RESEARCH §3 + 06-PATTERNS item 22):
--   v1.0.0       -> 1.00
--   v1.2.3       -> 1.20  (patch digit dropped per MoneyMoney <major>.<two-digit-minor> convention)
--   v0.10.0      -> 0.10
--   v1.0.0-rc.1  -> 1.00  (rc + patch dropped — `^v(%d+)%.(%d+)` capture only)
--   unset env    -> 0.00 (no exact-match tag) OR a numeric local tag — both tolerated
--   --verify     -> reproducible across two consecutive invocations under same env
--
-- The spec drives `tools/build.lua` via `os.execute` and reads the resulting
-- `dist/paypal-pos.lua` (binary mode). No MoneyMoney mocks are required since
-- the spec exercises only the build pipeline.

-- ---------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------
-- P6-R-08: drive tools/build.lua against a per-spec tmpfile via the
-- BUILD_OUT_PATH env var so spec invocations do not clobber the canonical
-- dist/paypal-pos.lua a developer or CI is inspecting. Each spec generates
-- its own path under os.tmpname(); cleanup happens in an after_each hook.

-- Track every tmp path the suite created so the after_each block can remove
-- both the main file and the build's TMP_PATH (.tmp) sidecar.
local _tmp_paths = {}

local function fresh_tmp_path()
  local p = os.tmpname()
  -- os.tmpname() on some platforms returns a path under /var/folders/...;
  -- the returned name is unique. Track it for cleanup.
  _tmp_paths[#_tmp_paths + 1] = p
  return p
end

-- Read an arbitrary path's content. Raises on missing file.
local function read_file(path)
  local f, err = io.open(path, "rb")
  if not f then
    error("build_version_substitution_spec: cannot read " .. tostring(path)
      .. ": " .. tostring(err))
  end
  local content = f:read("*a")
  f:close()
  return content
end

-- Every build invocation starts from a clean ref environment. release.yml runs
-- busted with GITHUB_REF_TYPE=tag and the tag in GITHUB_REF_NAME; a spec that
-- overrides only one of them would inherit the other and trip the strict
-- tag gate (MM-C-13) in the release job while passing in PR CI.
local CLEAN_REF_ENV = "env -u GITHUB_REF_NAME -u GITHUB_REF_TYPE "

-- Run `tools/build.lua` with an env prefix and the tmp BUILD_OUT_PATH.
-- The env prefix is shell-prepended exactly as before (callers pass things
-- like "GITHUB_REF_NAME=v1.0.0" or "env -u GITHUB_REF_NAME").
-- Returns (ok, out_path) so callers can read the artifact at out_path.
local function run_build(env_prefix)
  local out_path = fresh_tmp_path()
  local cmd = CLEAN_REF_ENV .. (env_prefix or "")
    .. " BUILD_OUT_PATH=" .. out_path
    .. " lua tools/build.lua >/dev/null 2>&1"
  local ok = os.execute(cmd)
  return ok, out_path
end

-- ---------------------------------------------------------------------------
-- describe block
-- ---------------------------------------------------------------------------

describe("BUILD-03: __VERSION__ substitution (D-73)", function()

  -- Per P6-R-08: spec invocations of tools/build.lua write to per-test
  -- tmpfiles (via $BUILD_OUT_PATH), not to dist/paypal-pos.lua. This
  -- after_each removes every tmp file the suite created plus its .tmp
  -- sidecar so we never leak files under /var/folders or /tmp.
  after_each(function()
    for _, p in ipairs(_tmp_paths) do
      os.remove(p)
      os.remove(p .. ".tmp")
    end
    _tmp_paths = {}
  end)

  it("v1.0.0 substitutes to 1.00", function()
    local ok, out_path = run_build("GITHUB_REF_NAME=v1.0.0")
    assert.is_truthy(ok)
    local content = read_file(out_path)
    assert.is_truthy(content:find("version%s*=%s*1%.00,"),
      "expected `version = 1.00,` in artifact under GITHUB_REF_NAME=v1.0.0")
    assert.is_nil(content:find("__VERSION__"),
      "__VERSION__ token must be fully substituted")
  end)

  it("v1.2.3 substitutes to 1.20 (patch dropped)", function()
    local ok, out_path = run_build("GITHUB_REF_NAME=v1.2.3")
    assert.is_truthy(ok)
    local content = read_file(out_path)
    assert.is_truthy(content:find("version%s*=%s*1%.20,"),
      "expected `version = 1.20,` in artifact under GITHUB_REF_NAME=v1.2.3")
    assert.is_nil(content:find("__VERSION__"))
  end)

  it("v0.10.0 substitutes to 0.10", function()
    local ok, out_path = run_build("GITHUB_REF_NAME=v0.10.0")
    assert.is_truthy(ok)
    local content = read_file(out_path)
    assert.is_truthy(content:find("version%s*=%s*0%.10,"),
      "expected `version = 0.10,` in artifact under GITHUB_REF_NAME=v0.10.0")
    assert.is_nil(content:find("__VERSION__"))
  end)

  it("v1.0.0-rc.1 substitutes to 1.00 (rc + patch dropped)", function()
    local ok, out_path = run_build("GITHUB_REF_NAME=v1.0.0-rc.1")
    assert.is_truthy(ok)
    local content = read_file(out_path)
    assert.is_truthy(content:find("version%s*=%s*1%.00,"),
      "expected `version = 1.00,` for v1.0.0-rc.1 (rc dropped per ^v(%d+)%.(%d+))")
    assert.is_nil(content:find("__VERSION__"))
  end)

  it("dev fallback (unset GITHUB_REF_NAME) substitutes to 0.00 or local-tag-derived numeric", function()
    -- `env -u VAR` works on both BSD (macOS) and GNU (Linux) `env`.
    local ok, out_path = run_build("env -u GITHUB_REF_NAME")
    assert.is_truthy(ok)
    local content = read_file(out_path)
    assert.is_nil(content:find("__VERSION__"),
      "__VERSION__ token must be fully substituted even in dev fallback")
    -- Tolerate either dev fallback (`0.00`) OR a numeric local exact-match tag.
    -- The regex matches `version = <int>.<int>,` with any number of digits.
    assert.is_truthy(content:find("version%s*=%s*%d+%.%d+,"),
      "expected `version = N.NN,` (dev fallback 0.00 or local tag) in artifact")
  end)

  it("DEV BUILD banner appears for dev fallback and is absent for tagged builds", function()
    -- Tagged build: line 2 should NOT contain 'DEV BUILD'.
    local ok_tagged, tagged_path = run_build("GITHUB_REF_NAME=v1.0.0")
    assert.is_truthy(ok_tagged)
    local tagged = read_file(tagged_path)
    local lines_tagged = {}
    for line in tagged:gmatch("[^\n]*") do
      lines_tagged[#lines_tagged + 1] = line
      if #lines_tagged >= 4 then break end
    end
    assert.is_nil(lines_tagged[2] and lines_tagged[2]:find("DEV BUILD"),
      "DEV BUILD banner must NOT appear for tagged builds (got line 2: "
        .. tostring(lines_tagged[2]) .. ")")

    -- Dev fallback: line 2 should contain 'DEV BUILD' when version resolves to 0.00.
    -- Setting GITHUB_REF_NAME="dev-test" defeats tier 1 (no `^v%d` match), but on
    -- CI at a tagged commit `git describe --tags --exact-match` still resolves to
    -- the live tag and overrides via tier 2. Setting GIT_DIR=/nonexistent forces
    -- BOTH git invocations (tier 2 + tier 3) to fail; resolve_version_string then
    -- returns "dev-unknown" → version_to_number_string returns "0.00" → DEV BUILD
    -- banner is emitted. This makes the test stable on CI release builds too.
    local ok_dev, dev_path = run_build("GIT_DIR=/nonexistent GITHUB_REF_NAME=dev-test")
    assert.is_truthy(ok_dev)
    local dev = read_file(dev_path)
    local lines_dev = {}
    for line in dev:gmatch("[^\n]*") do
      lines_dev[#lines_dev + 1] = line
      if #lines_dev >= 4 then break end
    end
    assert.is_truthy(lines_dev[2] and lines_dev[2]:find("DEV BUILD"),
      "DEV BUILD banner must appear on line 2 for dev fallback (got line 2: "
        .. tostring(lines_dev[2]) .. ")")
  end)

  it("--verify is reproducible per-tag (two consecutive invocations exit 0)", function()
    -- --verify reads OUTPUT_PATH/TMP_PATH from build.lua's module state.
    -- Route both through BUILD_OUT_PATH so the verify pair also lands
    -- on tmpfiles instead of dist/.
    local out_path = fresh_tmp_path()
    local cmd = CLEAN_REF_ENV .. "GITHUB_REF_NAME=v1.0.0 BUILD_OUT_PATH=" .. out_path
      .. " lua tools/build.lua --verify >/dev/null 2>&1"
    local ok1 = os.execute(cmd)
    local ok2 = os.execute(cmd)
    assert.is_truthy(ok1, "first --verify run must succeed for GITHUB_REF_NAME=v1.0.0")
    assert.is_truthy(ok2, "second --verify run must succeed for GITHUB_REF_NAME=v1.0.0")
  end)

end)

-- ---------------------------------------------------------------------------
-- MM-C-13 (#111): strict release-tag validation
-- ---------------------------------------------------------------------------
-- A tag ref must match ^v%d+.%d+.%d+$ or ^v%d+.%d+.%d+-rc.%d+$ (the same
-- patterns release.yml triggers on). Anything else aborts the build instead
-- of falling back silently or being spliced into the artifact.

-- Run the build with a shell env prefix and capture merged output + exit code.
local function run_build_capture(env_prefix)
  local out_path = fresh_tmp_path()
  local cmd = CLEAN_REF_ENV .. (env_prefix or "")
    .. " BUILD_OUT_PATH=" .. out_path
    .. " lua tools/build.lua 2>&1; echo __EXIT__:$?"
  local h = io.popen(cmd, "r")
  local raw = h:read("*a")
  h:close()
  return raw, tonumber(raw:match("__EXIT__:(%d+)")), out_path
end

describe("MM-C-13: strict version tag (#111)", function()

  after_each(function()
    for _, p in ipairs(_tmp_paths) do
      os.remove(p)
      os.remove(p .. ".tmp")
    end
    _tmp_paths = {}
  end)

  local bad_tags = {
    "v1.0.0%", 'v1.0.0"', "v1", "v1.0", "v1.0.0-rc", "v1.0.0-rc.", "v1.0.0-beta.1",
    "v1.0.0-rc.1x", "v1.0.0 ", "v1.0.0\\n", "v1.0.0%1", "v01.x.0", "V1.0.0", "1.0.0",
    "v1.0.0-rc.1-rc.2", "v1.0.0.0",
  }

  for _, tag in ipairs(bad_tags) do
    it("rejects tag ref name " .. string.format("%q", tag), function()
      local out, code, out_path = run_build_capture(
        "GITHUB_REF_TYPE=tag GITHUB_REF_NAME='" .. tag .. "'")
      assert.are.equal(1, code, "build must exit 1 (output: " .. out .. ")")
      assert.is_truthy(out:find("BUILD ERROR", 1, true), "expected BUILD ERROR (got: " .. out .. ")")
      local f = io.open(out_path, "rb")
      local written = f and f:read("*a") or ""
      if f then f:close() end
      assert.are.equal("", written, "no artifact may be written for an invalid tag")
    end)
  end

  it("rejects a tag ref with an empty name", function()
    local out, code = run_build_capture("GITHUB_REF_TYPE=tag GITHUB_REF_NAME=''")
    assert.are.equal(1, code, out)
  end)

  it("accepts v1.2.3 and v1.0.0-rc.1 on a tag ref and embeds the tag verbatim", function()
    for _, tag in ipairs({ "v1.2.3", "v1.0.0-rc.1", "v10.20.30" }) do
      local out, code, out_path = run_build_capture(
        "GITHUB_REF_TYPE=tag GITHUB_REF_NAME=" .. tag)
      assert.are.equal(0, code, out)
      local content = read_file(out_path)
      assert.is_truthy(content:find('VERSION_TAG = "' .. tag .. '"', 1, true),
        "artifact must carry VERSION_TAG = \"" .. tag .. "\"")
    end
  end)

  it("lets a non-tag ref with an invalid name fall through to the dev build", function()
    -- GIT_DIR=/nonexistent defeats the local tiers so the result is stable
    -- even when the checkout sits on a release tag.
    local out, code, out_path = run_build_capture(
      "GIT_DIR=/nonexistent GITHUB_REF_TYPE=branch GITHUB_REF_NAME='v1.0.0%'")
    assert.are.equal(0, code, out)
    local content = read_file(out_path)
    assert.is_truthy(content:find('VERSION_TAG = "DEV"', 1, true))
    assert.is_truthy(content:find("version%s*=%s*0%.00,"))
  end)

  it("never lets a '%' reach the substitution as a pattern replacement", function()
    -- Regression for the gsub splice: a plain-string replacement containing
    -- '%1' raises "invalid capture index"; a function replacement cannot.
    local out, code = run_build_capture("GIT_DIR=/nonexistent GITHUB_REF_NAME='v1.0.0%1'")
    assert.are.equal(0, code, out)
  end)

  describe("local exact-match tag tier", function()
    local repo_dir

    setup(function()
      local has_vcs = os.execute("command -v git >/dev/null 2>&1")
      if not has_vcs then return end
      repo_dir = os.tmpname()
      os.remove(repo_dir)
      os.execute("mkdir -p " .. repo_dir)
      local function vcs(args)
        return os.execute("git -C " .. repo_dir .. " -c commit.gpgsign=false -c tag.gpgsign=false"
          .. " -c user.name=spec -c user.email=spec@example.invalid " .. args .. " >/dev/null 2>&1")
      end
      vcs("init -q")
      vcs("commit -q --allow-empty -m spec")
      vcs("tag 'v1.0.0%x'")
    end)

    teardown(function()
      if repo_dir then os.execute("rm -rf " .. repo_dir) end
    end)

    it("applies the strict check to `describe` output too", function()
      if not repo_dir then return pending("no version control binary available") end
      local out, code, out_path = run_build_capture(
        "env -u GITHUB_REF_NAME -u GITHUB_REF_TYPE GIT_DIR=" .. repo_dir .. "/.git")
      assert.are.equal(0, code, out)
      local content = read_file(out_path)
      assert.is_truthy(content:find('VERSION_TAG = "DEV"', 1, true),
        "a malformed local tag must not become the version tag")
    end)
  end)

end)
