-- spec/sast_overrides_spec.lua
-- Guard the SAST lockfile override mechanism (issue #114).
--
-- requirements/sast.overrides lifts transitive pins that semgrep itself holds
-- on vulnerable versions; requirements/sast.txt is compiled with
-- `uv pip compile --override requirements/sast.overrides`. The version
-- comparison happens in the "Verify lockfile honours overrides" step of
-- sast.yml (it needs `packaging`); these specs only guard the wiring, as text:
--   * the verify step exists, after the install step and before Semgrep runs
--   * the lockfile header records the --override flag
--   * every override names a package that the lockfile actually pins

local WORKFLOW = ".github/workflows/sast.yml"
local LOCKFILE = "requirements/sast.txt"
local OVERRIDES = "requirements/sast.overrides"

local function read_file(path)
  local f = assert(io.open(path, "rb"), "cannot open " .. path)
  local content = f:read("*a")
  f:close()
  return content
end

local function split_lines(text)
  local lines = {}
  for line in (text .. "\n"):gmatch("(.-)\r?\n") do
    lines[#lines + 1] = line
  end
  return lines
end

-- PEP 503 normalisation, enough for the names used here.
local function normalize(name)
  return (name:lower():gsub("[-_.]+", "-"))
end

describe("SAST lockfile overrides (#114)", function()
  it("(a) the verify step sits after install and before the Semgrep run", function()
    local wf = read_file(WORKFLOW)
    local install = wf:find("- name: Install Semgrep (hash-pinned)", 1, true)
    local verify = wf:find("- name: Verify lockfile honours overrides", 1, true)
    local run = wf:find("- name: Run Semgrep", 1, true)
    assert.is_truthy(install, "install step missing")
    assert.is_truthy(verify, "verify step missing")
    assert.is_truthy(run, "Run Semgrep step missing")
    assert.is_true(install < verify, "verify must come after the install step")
    assert.is_true(verify < run, "verify must come before the Run Semgrep step")
  end)

  it("(b) the lockfile header records --override requirements/sast.overrides", function()
    local header = {}
    for _, line in ipairs(split_lines(read_file(LOCKFILE))) do
      if not line:match("^#") then break end
      header[#header + 1] = line
    end
    local text = table.concat(header, "\n")
    assert.is_truthy(text:find("uv pip compile", 1, true),
      "lockfile must be compiled by uv (pip-compile cannot override pins)")
    assert.is_truthy(text:find("--override requirements/sast.overrides", 1, true),
      "lockfile header must record --override requirements/sast.overrides")
  end)

  it("(c) every override names a package pinned in the lockfile", function()
    local pinned = {}
    for _, line in ipairs(split_lines(read_file(LOCKFILE))) do
      local name = line:match("^([%w%._%-]+)==")
        or line:match("^([%w%._%-]+)%[[^%]]*%]==")
      if name then pinned[normalize(name)] = true end
    end

    local count = 0
    for _, raw in ipairs(split_lines(read_file(OVERRIDES))) do
      local line = raw:gsub("#.*$", ""):gsub("^%s+", ""):gsub("%s+$", "")
      if line ~= "" then
        count = count + 1
        local name = line:match("^([%w%._%-]+)")
        assert.is_truthy(name, "cannot parse override line: " .. line)
        assert.is_true(pinned[normalize(name)] == true,
          "override for " .. name .. " has no `" .. name .. "==` pin in " .. LOCKFILE)
      end
    end
    assert.is_true(count > 0, OVERRIDES .. " has no override lines; delete the file and the wiring")
  end)
end)
