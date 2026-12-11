-- tools/lua_strip.lua
-- Minimal Lua 5.4 lexer used by the build and artifact gates (issue #111).
--
-- Pure function module: no I/O, no globals, no state. Loaded with dofile().
--
--   local lex = dofile("tools/lua_strip.lua")
--   local code, strings, comments = lex.strip(source)
--   -- code     : source with comments removed and every string literal
--   --            replaced by the placeholder `""`. Newlines that were inside
--   --            a removed comment or literal are preserved so line numbers
--   --            of the remaining code stay identical to the input.
--   -- strings  : array of { value = <decoded content>, line = <first line>,
--   --            pos = <index of the placeholder in `code`> }
--   -- comments : array of { text = <comment body>, line = <first line> }
--   -- On malformed input (unterminated string/comment, invalid escape) the
--   -- function returns nil, "<message>" so gates can fail closed.
--
--   lex.identifiers(code) -> array of { name, pos, line, indexed }
--   -- `indexed` is true when the name is a field/method selector
--   -- (`a.name`, `a:name`) rather than a bare identifier. A leading `..`
--   -- (concatenation) does not count as a selector.

local M = {}

local PLACEHOLDER = '""'

local SIMPLE_ESCAPES = {
  a = "\a", b = "\b", f = "\f", n = "\n", r = "\r", t = "\t", v = "\v",
  ["\\"] = "\\", ['"'] = '"', ["'"] = "'",
}

local function count_newlines(s)
  local _, n = s:gsub("\n", "")
  return n
end

-- At src[i] == "[": returns the level and the index right after the opening
-- long bracket when src[i..] starts a long bracket, otherwise nil.
local function long_bracket_open(src, i)
  local eqs = src:match("^%[(=*)%[", i)
  if eqs then return #eqs, i + #eqs + 2 end
  return nil
end

-- Decodes one short-string escape starting at the backslash at src[m].
-- Returns decoded_text, next_index, newlines_consumed  or  nil, message.
local function decode_escape(src, m, n)
  local nx = src:sub(m + 1, m + 1)
  if SIMPLE_ESCAPES[nx] then
    return SIMPLE_ESCAPES[nx], m + 2, 0
  elseif nx == "\n" or nx == "\r" then
    local pair = src:sub(m + 1, m + 2)
    if pair == "\r\n" or pair == "\n\r" then return "\n", m + 3, 1 end
    return "\n", m + 2, 1
  elseif nx == "z" then
    local stop = src:find("[^ \t\r\n\f\v]", m + 2) or (n + 1)
    return "", stop, count_newlines(src:sub(m + 2, stop - 1))
  elseif nx == "x" then
    local hex = src:match("^%x%x", m + 2)
    if not hex then return nil, "invalid \\x escape" end
    return string.char(tonumber(hex, 16)), m + 4, 0
  elseif nx:match("%d") then
    local digits = src:match("^%d%d?%d?", m + 1)
    local v = tonumber(digits)
    if v > 255 then return nil, "decimal escape too large" end
    return string.char(v), m + 1 + #digits, 0
  elseif nx == "u" then
    local hex = src:match("^{(%x+)}", m + 2)
    if not hex then return nil, "invalid \\u escape" end
    local cp = tonumber(hex, 16)
    if cp > 0x7FFFFFFF then return nil, "utf-8 value too large" end
    return utf8.char(cp), m + 2 + #hex + 2, 0
  end
  return nil, "invalid escape sequence"
end

function M.strip(src)
  local out, strings, comments = {}, {}, {}
  local outlen = 0
  local line = 1
  local i, n = 1, #src

  local function emit(s)
    out[#out + 1] = s
    outlen = outlen + #s
  end

  -- A leading shebang line is not Lua code.
  if src:sub(1, 1) == "#" then
    local e = src:find("\n", 1, true) or (n + 1)
    i = e
  end

  while i <= n do
    local j = src:find("[%-\"'%[]", i)
    if not j then
      emit(src:sub(i))
      break
    end
    if j > i then
      local chunk = src:sub(i, j - 1)
      emit(chunk)
      line = line + count_newlines(chunk)
      i = j
    end

    local c = src:sub(i, i)
    if c == "-" then
      if src:sub(i + 1, i + 1) == "-" then
        local level, body = long_bracket_open(src, i + 2)
        if level then
          local closer = "]" .. string.rep("=", level) .. "]"
          local s, e = src:find(closer, body, true)
          if not s then
            return nil, string.format("unterminated long comment starting at line %d", line)
          end
          comments[#comments + 1] = { text = src:sub(body, s - 1), line = line }
          local nl = count_newlines(src:sub(i, e))
          emit(" " .. string.rep("\n", nl))
          line = line + nl
          i = e + 1
        else
          local e = src:find("\n", i, true) or (n + 1)
          comments[#comments + 1] = { text = src:sub(i + 2, e - 1), line = line }
          i = e
        end
      else
        emit("-")
        i = i + 1
      end

    elseif c == "[" then
      local level, body = long_bracket_open(src, i)
      if level then
        local closer = "]" .. string.rep("=", level) .. "]"
        local s, e = src:find(closer, body, true)
        if not s then
          return nil, string.format("unterminated long string starting at line %d", line)
        end
        local value = src:sub(body, s - 1)
        -- A newline directly after the opening bracket is not part of the string.
        if value:sub(1, 2) == "\r\n" or value:sub(1, 2) == "\n\r" then
          value = value:sub(3)
        elseif value:sub(1, 1) == "\n" or value:sub(1, 1) == "\r" then
          value = value:sub(2)
        end
        strings[#strings + 1] = { value = value, line = line, pos = outlen + 1 }
        local nl = count_newlines(src:sub(i, e))
        emit(PLACEHOLDER .. string.rep("\n", nl))
        line = line + nl
        i = e + 1
      else
        emit("[")
        i = i + 1
      end

    else -- c is a quote character
      local start_line = line
      local buf = {}
      local nl_total = 0
      local k = i + 1
      local stop_class = "[\\\n" .. c .. "]"
      while true do
        local m = src:find(stop_class, k)
        if not m then
          return nil, string.format("unterminated string starting at line %d", start_line)
        end
        buf[#buf + 1] = src:sub(k, m - 1)
        local ch = src:sub(m, m)
        if ch == c then
          k = m + 1
          break
        elseif ch == "\n" then
          return nil, string.format("unterminated string starting at line %d", start_line)
        else
          local text, nxt, nls = decode_escape(src, m, n)
          if not text then
            return nil, string.format("%s in string starting at line %d", nxt, start_line)
          end
          buf[#buf + 1] = text
          nl_total = nl_total + nls
          k = nxt
        end
      end
      strings[#strings + 1] = { value = table.concat(buf), line = start_line, pos = outlen + 1 }
      emit(PLACEHOLDER .. string.rep("\n", nl_total))
      line = line + nl_total
      i = k
    end
  end

  return table.concat(out), strings, comments
end

-- Returns every identifier-shaped token of already-stripped code.
function M.identifiers(code)
  local result = {}
  local line, last = 1, 1
  for s, name in code:gmatch("()([%a_][%w_]*)") do
    -- Skip tails of numerals such as `1e5` / `0xAB`: a name directly after a
    -- digit is not a stand-alone identifier.
    local before = s > 1 and code:sub(s - 1, s - 1) or ""
    if not before:match("%d") then
      line = line + count_newlines(code:sub(last, s - 1))
      last = s
      local prefix = code:sub(math.max(1, s - 64), s - 1)
      local indexed = false
      if prefix:match("%.%s*$") and not prefix:match("%.%.%s*$") then
        indexed = true
      elseif prefix:match("[^:]:%s*$") or prefix:match("^:%s*$") then
        indexed = true
      end
      result[#result + 1] = { name = name, pos = s, line = line, indexed = indexed }
    end
  end
  return result
end

return M
