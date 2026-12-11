-- spec/release_workflow_spec.lua
-- MM-CI-01 / MM-CI-05 (issue #110) — guard the release workflow's integrity gates.
--
-- release.yml is read as text and sliced per job by its job key (indent 2
-- under `jobs:`); no YAML library is needed, matching
-- spec/setup_branch_protection_checks_spec.lua. Asserted invariants:
--   * the publish job attests build provenance with the SHA-pinned action
--   * `id-token: write` / `attestations: write` exist ONLY in the publish job
--   * workflow-level permissions stay exactly `contents: read`
--   * verify-signed-tag refuses a tag whose commit is not on origin/main
--   * the attestation step runs before the release step

local WORKFLOW = ".github/workflows/release.yml"
local ATTEST_ACTION = "actions/attest-build-provenance@4d101475d8b20a2381f78447822ac1eab6504dd8"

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

-- Returns the workflow split into { header = <text before `jobs:`>,
-- jobs = { [key] = <job body text> } }.
local function slice_workflow(path)
  local lines = split_lines(read_file(path))
  local header, jobs = {}, {}
  local in_jobs, current = false, nil
  for _, line in ipairs(lines) do
    if not in_jobs then
      if line:match("^jobs:%s*$") then
        in_jobs = true
      else
        header[#header + 1] = line
      end
    else
      local key = line:match("^  ([%w_%-]+):%s*$")
      if key then
        current = key
        jobs[current] = {}
      end
      if current then
        local body = jobs[current]
        body[#body + 1] = line
      end
    end
  end
  for key, body in pairs(jobs) do
    jobs[key] = table.concat(body, "\n")
  end
  return { header = table.concat(header, "\n"), jobs = jobs }
end

local function count_plain(haystack, needle)
  local n, init = 0, 1
  while true do
    local s, e = haystack:find(needle, init, true)
    if not s then return n end
    n = n + 1
    init = e + 1
  end
end

describe("release workflow integrity gates (MM-CI-01, MM-CI-05)", function()
  local wf

  setup(function()
    wf = slice_workflow(WORKFLOW)
  end)

  it("defines the three expected jobs", function()
    assert.is_string(wf.jobs["verify-signed-tag"])
    assert.is_string(wf.jobs["build-test-coverage-repro"])
    assert.is_string(wf.jobs["publish"])
  end)

  it("(a) publish attests provenance with the SHA-pinned action", function()
    assert.is_truthy(wf.jobs["publish"]:find("uses: " .. ATTEST_ACTION, 1, true),
      "publish job must use " .. ATTEST_ACTION)
    assert.is_truthy(wf.jobs["publish"]:find("subject-path:", 1, true),
      "attestation step must name its subject via subject-path")
  end)

  it("(b) id-token/attestations write permissions appear only in publish", function()
    for _, perm in ipairs({ "id-token: write", "attestations: write" }) do
      assert.is_truthy(wf.jobs["publish"]:find(perm, 1, true),
        "publish job must grant " .. perm)
      assert.are.equal(0, count_plain(wf.header, perm),
        perm .. " must not appear at workflow level")
      for key, body in pairs(wf.jobs) do
        if key ~= "publish" then
          assert.are.equal(0, count_plain(body, perm),
            perm .. " must not appear in job " .. key)
        end
      end
    end
    assert.is_truthy(wf.jobs["publish"]:find("contents: write", 1, true),
      "publish must keep contents: write for the release upload")
  end)

  it("(c) workflow-level permissions are exactly `contents: read`", function()
    local block = wf.header:match("\npermissions:%s*\n(.-)\n\n")
    assert.is_string(block, "top-level permissions block not found")
    local entries = {}
    for line in block:gmatch("[^\n]+") do
      local code = line:gsub("%s+#.*$", "")
      if code:match("%S") then entries[#entries + 1] = (code:gsub("^%s+", "")) end
    end
    assert.are.same({ "contents: read" }, entries)
  end)

  it("(d) verify-signed-tag requires the tagged commit to be on origin/main", function()
    local job = wf.jobs["verify-signed-tag"]
    assert.is_truthy(job:find("merge-base --is-ancestor", 1, true),
      "verify-signed-tag must run git merge-base --is-ancestor")
    assert.is_truthy(job:find("origin/main", 1, true),
      "the ancestry check must be against origin/main")
    assert.is_truthy(job:find("^{commit}", 1, true),
      "the tag must be peeled with ^{commit}")
    assert.is_truthy(job:find("GITHUB_SHA", 1, true),
      "the peeled commit must be compared with GITHUB_SHA")
    assert.is_nil(job:find("${{ github.ref_name }}", 1, true),
      "no expression interpolation of the tag name inside run:")
  end)

  it("(e) the attestation step runs before the release step", function()
    local job = wf.jobs["publish"]
    local attest = job:find(ATTEST_ACTION, 1, true)
    local release = job:find("softprops/action-gh-release@", 1, true)
    assert.is_truthy(attest, "attestation step missing")
    assert.is_truthy(release, "release step missing")
    assert.is_true(attest < release, "attest must precede the release step")
  end)

  it("(f) release notes join subject and body with a real newline", function()
    -- git for-each-ref (`git tag -l --format`) has no `%n`; it needs `%0a`.
    -- With `%n` the v1.0.1 and v1.0.2 notes started with a literal
    -- "Release vX.Y.Z%n%n" line.
    local job = wf.jobs["build-test-coverage-repro"]
    local fmt = job:match("git tag %-l %-%-format='([^']*)'")
    assert.is_string(fmt, "release-notes extraction not found")
    assert.is_nil(fmt:find("%n", 1, true), "for-each-ref does not expand %n: " .. fmt)
    assert.is_truthy(fmt:find("%(contents:subject)%0a%0a%(contents:body)", 1, true),
      "subject and body must be separated by %0a%0a: " .. fmt)
  end)
end)
