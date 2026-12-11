-- tools/check_artifact.lua
-- Artifact and workflow gates (issue #111: MM-CI-06, MM-CI-08, MM-CI-10).
--
-- Replaces the grep pipelines that used to live inline in ci.yml. The checks
-- run on lexer output (tools/lua_strip.lua): comments are never scanned,
-- string literals are decoded and inspected on their own, and hosts are
-- compared exactly rather than by substring.
--
-- Module use (specs):   local gates = dofile("tools/check_artifact.lua")
--   gates.check_egress(source)            -> findings
--   gates.check_d79(source)               -> findings
--   gates.check_workflow(text, filename)  -> findings
-- A finding is { line = <int>, msg = <string>, file = <string|nil> };
-- an empty list means the gate passed.
--
-- CLI use:
--   lua tools/check_artifact.lua [--egress|--d79] <artifact.lua>
--                                                         egress + D-79 (default)
--                                                         or just one of them
--   lua tools/check_artifact.lua --workflows <file.yml>... SEC-06 SHA pins
-- Exit codes: 0 pass, 1 gate violation, 2 usage or I/O error.

local script_path = debug.getinfo(1, "S").source:match("^@(.*)$") or "tools/check_artifact.lua"
local script_dir  = script_path:match("^(.*)/[^/]*$") or "."
local lex         = dofile(script_dir .. "/lua_strip.lua")

local M = {}

-- ---------------------------------------------------------------------------
-- Configuration
-- ---------------------------------------------------------------------------

-- Hosts the shipped artifact may mention. Compared EXACTLY (never by
-- substring). api.github.com serves the opt-in update check (src/update.lua).
M.ALLOWED_HOSTS = {
  ["oauth.zettle.com"]    = true,
  ["purchase.izettle.com"] = true,
  ["finance.izettle.com"] = true,
  ["api.github.com"]      = true,
}

-- The one exact-literal exception: the Lua match pattern M_update._safe_url
-- uses to validate the release link before it is shown to the user. The
-- plugin never connects to it. Only the whole literal matches; this is not a
-- github.com allowance.
M.UPDATE_LINK_PATTERN = "^https://github%.com/yves%-vogl/moneymoney%-paypal%-pos%-extension/"

-- Dotted tokens inside string literals that are i18n keys, log scopes or other
-- non-host names. Only the first label is compared, and only against the
-- namespaces src/ actually uses; extend the set when a new key family appears.
-- Residual risk (unchanged from the grep gate this replaces): a hostname whose
-- first label equals one of these namespaces is not reported as a bare host.
-- Full URLs are still validated exactly, regardless of this list.
M.NON_HOST_NAMESPACES = {
  account = true, transaction = true, credential = true, error = true,
  purpose = true, http = true, finance = true, mapping = true, auth = true,
  entry = true, update = true, method = true, pagination = true,
  purchases = true,
  -- log scopes `M_<module>.<function>` (lower-cased before the lookup)
  m_pagination = true, m_purchases = true, m_finance = true,
}

-- Exact non-host tokens: the MoneyMoney API name in a message and the
-- GitHub media type `application/vnd.github+json`.
M.NON_HOST_TOKENS = {
  ["mm.sleep"] = true,
  ["vnd.github"] = true,
}

local D79_SENTINEL = "D-79-allowed"

local function finding(line, msg, file)
  return { line = line, msg = msg, file = file }
end

-- ---------------------------------------------------------------------------
-- Egress allowlist gate (MM-CI-08)
-- ---------------------------------------------------------------------------

-- Parses every scheme://authority in a literal and returns a list of
-- problems (strings) for hosts that are not exactly allowlisted.
local function url_problems(value)
  local problems = {}
  for scheme, authority in value:gmatch("(%a[%w%+%.%-]*)://([^/?#%s\"']*)") do
    local host = authority
    if authority:find("@", 1, true) then
      problems[#problems + 1] = string.format("userinfo in URL authority: %s://%s", scheme, authority)
      host = authority:match("([^@]*)$")
    end
    host = host:gsub(":%d*$", ""):lower()
    if not M.ALLOWED_HOSTS[host] then
      problems[#problems + 1] = string.format("host not on the egress allowlist: %q (in %s://%s)",
        host, scheme, authority)
    end
  end
  return problems
end

-- Returns the dotted tokens of a literal that look like scheme-less hostnames:
-- two or more labels ending in an alphabetic TLD, or a dotted-quad.
local function bare_host_tokens(value)
  local found = {}
  for token in value:gmatch("[%w_%-%.]+") do
    token = token:gsub("^%.+", ""):gsub("%.+$", "")
    if token:find(".", 1, true) then
      local labels, ok = {}, true
      for label in (token .. "."):gmatch("([^.]*)%.") do
        if label == "" or label:find("[^%w_%-]") then ok = false end
        labels[#labels + 1] = label
      end
      if ok and #labels >= 2 then
        local tld = labels[#labels]
        if tld:match("^%a%a+$") then
          found[#found + 1] = token
        elseif #labels == 4 and token:match("^%d+%.%d+%.%d+%.%d+$") then
          found[#found + 1] = token
        end
      end
    end
  end
  return found
end

-- Checks that every `M_update.API_HOST = "<literal>"` assignment in the code
-- uses an allowlisted host. Returns the number of assignments and a list of
-- problems.
local function api_host_assignments(code, strings_by_pos)
  local count, problems = 0, {}
  local init = 1
  while true do
    local s, e = code:find("M_update%.API_HOST%s*=", init)
    if not s then break end
    if code:sub(e + 1, e + 1) ~= "=" then
      count = count + 1
      local after = code:match("^%s*()", e + 1)
      local rec = strings_by_pos[after]
      if not rec or not M.ALLOWED_HOSTS[rec.value] then
        problems[#problems + 1] = "M_update.API_HOST must be assigned an allowlisted host literal"
      end
    end
    init = e + 1
  end
  return count, problems
end

function M.check_egress(source)
  local findings = {}
  local code, strings = lex.strip(source)
  if not code then
    return { finding(0, "lexer: " .. tostring(strings)) }
  end

  local strings_by_pos = {}
  for _, rec in ipairs(strings) do strings_by_pos[rec.pos] = rec end

  local host_assignments, host_problems = api_host_assignments(code, strings_by_pos)
  for _, p in ipairs(host_problems) do findings[#findings + 1] = finding(0, p) end

  for _, rec in ipairs(strings) do
    local value = rec.value
    if value ~= M.UPDATE_LINK_PATTERN then
      -- A scheme-only literal is only ever used to build a URL by
      -- concatenation, which hides the host from every static check.
      if value:match("^%a[%w%+%.%-]*://$") then
        local tail = code:sub(rec.pos + 2)
        local allowed = host_assignments > 0 and #host_problems == 0
          and tail:match("^%s*%.%.%s*M_update%.API_HOST%f[^%w_]") ~= nil
        if not allowed then
          findings[#findings + 1] = finding(rec.line,
            string.format("scheme-only literal %q used for URL concatenation", value))
        end
      end
      if not value:match("^%a[%w%+%.%-]*://$") then
        for _, p in ipairs(url_problems(value)) do
          findings[#findings + 1] = finding(rec.line, p)
        end
      end
      for _, token in ipairs(bare_host_tokens(value)) do
        local lowered = token:lower()
        local namespace = lowered:match("^([^.]+)%.")
        if not M.ALLOWED_HOSTS[lowered] and not M.NON_HOST_TOKENS[lowered]
            and not M.NON_HOST_NAMESPACES[namespace] then
          findings[#findings + 1] = finding(rec.line,
            string.format("scheme-less hostname-like token not on the egress allowlist: %q", token))
        end
      end
    end
  end
  return findings
end

-- ---------------------------------------------------------------------------
-- D-79 gate (MM-CI-10): no raw print / io.write in the shipped artifact
-- ---------------------------------------------------------------------------
-- Every shipped log line must flow through M_log.* (which redacts credentials
-- before emitting). The single emission point in src/log.lua carries the
-- sentinel `-- D-79-allowed: M_log emission point` in a comment on the same
-- line. Any `print` or `io` identifier — call, alias or table field, in any
-- position — on another line fails the gate, and so does a second sentinel
-- line.

function M.check_d79(source)
  local findings = {}
  local code, _, comments = lex.strip(source)
  if not code then
    return { finding(0, "lexer: " .. tostring(_)) }
  end

  local sentinel_lines = {}
  for _, c in ipairs(comments) do
    if c.text:find(D79_SENTINEL, 1, true) then sentinel_lines[c.line] = true end
  end

  local allowed_seen = {}
  local allowed_count = 0
  for _, id in ipairs(lex.identifiers(code)) do
    if id.name == "print" or id.name == "io" then
      if sentinel_lines[id.line] then
        if not allowed_seen[id.line] then
          allowed_seen[id.line] = true
          allowed_count = allowed_count + 1
          if allowed_count > 1 then
            findings[#findings + 1] = finding(id.line,
              "more than one " .. D79_SENTINEL .. " emission point")
          end
        end
      else
        findings[#findings + 1] = finding(id.line,
          string.format("raw `%s` in shipped code (must use M_log)", id.name))
      end
    end
  end
  return findings
end

-- ---------------------------------------------------------------------------
-- SEC-06 gate (MM-CI-06): every `uses:` is pinned to a 40-hex commit SHA
-- ---------------------------------------------------------------------------
-- Positive match: the value must be `owner/repo[/path]@<40 lowercase hex>`
-- followed only by optional whitespace and a `# comment`, or a local `./`
-- path. Everything else fails: floating tags, digit-leading refs, docker://
-- refs, quoted values, flow-style mappings, and a SHA that appears only in
-- the trailing comment.

local function valid_uses(ref)
  if ref:match("^%./") then return true end
  local path, sha = ref:match("^(.-)@([^@]*)$")
  if not path then return false end
  if #sha ~= 40 or sha:find("[^0-9a-f]") then return false end
  local owner, _, sub = path:match("^([%w%._%-]+)/([%w%._%-]+)(.*)$")
  if not owner then return false end
  if sub ~= "" and not sub:match("^/[%w%._/%-]+$") then return false end
  return true
end

function M.check_workflow(text, filename)
  local findings = {}
  local lineno = 0
  for raw in (text .. "\n"):gmatch("([^\n]*)\n") do
    lineno = lineno + 1
    local line = raw:gsub("\r$", "")
    if not line:match("^%s*#") then
      local value = line:match("^%s*%-?%s*uses%s*:%s*(.-)%s*$")
      if value then
        local ref, rest = value:match("^(%S*)(.*)$")
        local rest_ok = rest == "" or rest:match("^%s+#") ~= nil
        if ref == "" or not rest_ok or not valid_uses(ref) then
          findings[#findings + 1] = finding(lineno,
            "uses: reference is not pinned to a 40-hex commit SHA: " .. value, filename)
        end
      elseif line:match("^%s*%-?%s*[\"']uses[\"']%s*:") or line:match("[{,]%s*uses%s*:") then
        findings[#findings + 1] = finding(lineno,
          "quoted or flow-style uses: is not allowed (cannot be verified): " .. line, filename)
      end
    end
  end
  return findings
end

-- ---------------------------------------------------------------------------
-- CLI
-- ---------------------------------------------------------------------------

local function read_file(path)
  local f, err = io.open(path, "rb")
  if not f then return nil, err end
  local content = f:read("*a")
  f:close()
  return content
end

local function report(label, path, findings)
  for _, f in ipairs(findings) do
    io.stderr:write(string.format("FAIL: %s: %s:%d: %s\n", label, f.file or path, f.line, f.msg))
  end
end

local USAGE = "usage: lua tools/check_artifact.lua [--egress|--d79] <artifact.lua>\n"
  .. "       lua tools/check_artifact.lua --workflows <file.yml>...\n"

function M.main(args)
  if args[1] == "--workflows" then
    if #args < 2 then
      io.stderr:write(USAGE)
      return 2
    end
    local total, pinned = 0, 0
    for i = 2, #args do
      local text, err = read_file(args[i])
      if not text then
        io.stderr:write("ERROR: cannot read " .. args[i] .. ": " .. tostring(err) .. "\n")
        return 2
      end
      local findings = M.check_workflow(text, args[i])
      report("SEC-06", args[i], findings)
      total = total + #findings
      for _ in text:gmatch("\n%s*%-?%s*uses%s*:") do pinned = pinned + 1 end
    end
    if total > 0 then return 1 end
    io.stdout:write(string.format("OK: %d SHA-pinned uses: refs across %d workflow file(s)\n",
      pinned, #args - 1))
    return 0
  end

  local run_egress, run_d79 = true, true
  local path = args[1]
  if args[1] == "--egress" then
    run_d79, path = false, args[2]
  elseif args[1] == "--d79" then
    run_egress, path = false, args[2]
  end
  if not path or path:sub(1, 2) == "--" or #args > (path == args[1] and 1 or 2) then
    io.stderr:write(USAGE)
    return 2
  end
  local source, err = read_file(path)
  if not source then
    io.stderr:write("ERROR: cannot read " .. path .. ": " .. tostring(err) .. "\n")
    return 2
  end

  local egress = run_egress and M.check_egress(source) or {}
  local d79    = run_d79 and M.check_d79(source) or {}
  report("egress allowlist", path, egress)
  report("D-79", path, d79)
  if #egress + #d79 > 0 then return 1 end
  if run_egress then
    io.stdout:write("OK: only allowlisted hosts in " .. path .. " (scheme + scheme-less)\n")
  end
  if run_d79 then
    io.stdout:write("OK: no raw print()/io.write()/aliased emitters in " .. path .. " (must use M_log)\n")
  end
  return 0
end

if arg and arg[0] and arg[0]:match("check_artifact%.lua$") then
  os.exit(M.main(arg))
end

return M
