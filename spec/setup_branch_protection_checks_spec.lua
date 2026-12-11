-- spec/setup_branch_protection_checks_spec.lua
-- P6-R-14 — assert that every CHECKS entry in tools/setup-branch-protection.sh
-- matches a `name:` declaration in some workflow file under .github/workflows/.
--
-- Why this spec exists
-- --------------------
-- tools/setup-branch-protection.sh registers required status-check contexts
-- with GitHub by NAME. The strings MUST match the `name:` field of the
-- corresponding workflow job byte-identically — if a job is renamed in
-- .github/workflows/*.yml without an in-lockstep update to the CHECKS array
-- (the CHECKS array in the script), branch protection will refuse to merge any
-- PR until the missing context arrives (which it never will). Failure mode:
-- silent — `gh api … /protection` does not validate that the contexts
-- actually correspond to jobs.
--
-- This spec walks both sides:
--   1. Extract CHECKS=("…" "…" …) from tools/setup-branch-protection.sh
--   2. Parse every .github/workflows/*.yml for its job-level `name:`
--      declarations and its `on:` trigger list.
--   3. For each CHECKS entry, assert (a) a workflow JOB with exactly that
--      `name:` exists and (b) that workflow has a `pull_request` trigger.
--      (b) matters because a required context that is only produced on
--      push/schedule never reports on a PR: with enforce_admins on, nothing
--      could be merged (MM-CI-02: "Scorecard analysis" was exactly that).
--      Set-membership, not set-equality — workflows may declare jobs we do
--      NOT enforce as required status checks.

-- Implementation note: parses with shell + Lua patterns rather than a
-- YAML parser so the spec stays portable (no yaml-lua rock dependency).

-- ---------------------------------------------------------------------------
-- Extract CHECKS array entries from the shell script.
-- Format being parsed (the CHECKS array in tools/setup-branch-protection.sh):
--   declare -a CHECKS=(
--     "Lint + tests + reproducible build"
--     "gitleaks secret scan"
--     ...
--   )
local function parse_checks_array(path)
  local f = assert(io.open(path, "rb"),
    "P6-R-14: cannot open " .. path)
  local content = f:read("*a")
  f:close()
  local out = {}
  -- Locate the array body, then pull every double-quoted string up to the
  -- closing paren. The trailing-paren guard prevents over-running into
  -- later code (e.g. an unrelated heredoc with stray quoted strings).
  local body = content:match("declare%s+%-a%s+CHECKS=%((.-)%)")
  assert(body, "P6-R-14: could not find `declare -a CHECKS=(...)` in " .. path)
  for entry in body:gmatch('"([^"]+)"') do
    out[#out + 1] = entry
  end
  return out
end

-- Parse one workflow file into:
--   job_names : set of job-level `name:` values (indent 4 under `jobs:`)
--   triggers  : set of event names under the top-level `on:` key
-- Tolerates quoted/unquoted names and trailing comments; also accepts the
-- inline forms `on: pull_request` and `on: [push, pull_request]`.
local function strip_quotes(v)
  v = v:gsub("^%s+", ""):gsub("%s+$", "")
  v = v:gsub('^"(.-)"$', "%1"):gsub("^'(.-)'$", "%1")
  return v
end

local function parse_workflow(path)
  local f = assert(io.open(path, "rb"),
    "P6-R-14: cannot open " .. path)
  local content = f:read("*a")
  f:close()
  local job_names, triggers = {}, {}
  local section = nil
  for line in content:gmatch("[^\n]+") do
    local nocomment = line:gsub("%s+#.*$", "")
    if not line:match("^%s*#") then
      local top = nocomment:match("^([%w_%-]+):")
      if top then
        section = top
        local inline = nocomment:match("^on:%s*(.+)$")
        if inline then
          for ev in inline:gmatch("[%w_]+") do triggers[ev] = true end
        end
      elseif section == "on" then
        local ev = nocomment:match("^  ([%w_]+):")
        if ev then triggers[ev] = true end
      elseif section == "jobs" then
        local n = nocomment:match("^    name:%s*(.+)$")
        if n then job_names[strip_quotes(n)] = true end
      end
    end
  end
  return job_names, triggers
end

-- name -> { path = ..., triggers = {...} } for every workflow job.
local function collect_all_jobs()
  local handle = assert(io.popen("ls .github/workflows/*.yml 2>/dev/null"),
    "P6-R-14: ls .github/workflows failed")
  local jobs = {}
  for path in handle:lines() do
    local names, triggers = parse_workflow(path)
    for n in pairs(names) do
      jobs[n] = { path = path, triggers = triggers }
    end
  end
  handle:close()
  return jobs
end

-- ---------------------------------------------------------------------------
describe("P6-R-14: setup-branch-protection CHECKS array matches workflow job names", function()

  it("every CHECKS entry corresponds to a declared workflow job `name:`", function()
    local checks = parse_checks_array("tools/setup-branch-protection.sh")
    assert.is_true(#checks >= 1,
      "expected at least one CHECKS entry; parsing may have failed")

    local jobs = collect_all_jobs()
    assert.is_true(next(jobs) ~= nil,
      "expected at least one workflow job `name:` declaration; parsing may have failed")

    for _, ctx in ipairs(checks) do
      assert.is_truthy(jobs[ctx],
        "P6-R-14: CHECKS entry '" .. ctx .. "' does NOT match any workflow job `name:` declaration. " ..
        "Either rename a job in .github/workflows/*.yml to match, or remove the entry from " ..
        "tools/setup-branch-protection.sh's CHECKS array.")
    end
  end)

  it("every CHECKS entry is produced by a workflow with a pull_request trigger", function()
    local checks = parse_checks_array("tools/setup-branch-protection.sh")
    local jobs = collect_all_jobs()

    for _, ctx in ipairs(checks) do
      local job = jobs[ctx]
      assert.is_truthy(job,
        "MM-CI-02: no workflow job is named '" .. ctx .. "'")
      assert.is_true(job.triggers.pull_request == true,
        "MM-CI-02: required check '" .. ctx .. "' is declared in " .. job.path ..
        " but that workflow has no `pull_request` trigger, so the check never reports " ..
        "on a PR and, with enforce_admins on, nothing could merge. Remove the entry " ..
        "from CHECKS or add a pull_request trigger.")
    end
  end)

  it("at least 4 CHECKS entries are registered (live required-check baseline)", function()
    -- Defensive floor: the live protection requires four contexts (CI test,
    -- gitleaks, commit-lint, Semgrep). A future accidental truncation (e.g.
    -- an editor mishap or partial rebase) that shrinks the array would
    -- silently weaken branch protection. The floor catches it.
    local checks = parse_checks_array("tools/setup-branch-protection.sh")
    assert.is_true(#checks >= 4,
      "P6-R-14: CHECKS array has " .. tostring(#checks) ..
      " entries; expected >= 4 (CI test, gitleaks, commit-lint, Semgrep).")
  end)

end)
