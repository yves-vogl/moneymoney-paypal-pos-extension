-- src/update.lua
-- Phase 7 / D-83: optional Github-Release update check (OPT-IN).
--
-- Maintainer decision 2026-12-11: the check is OFF by default. It only runs
-- when the user types "ein" / "an" / "on" / "true" / "1" / "ja" / "yes" into
-- the optional second credential field "Update-Check" (stored in
-- M_update.OPT_IN by InitializeSession2). RefreshAccount runs it AFTER the
-- data fetch, inside pcall, so a GitHub outage never affects the refresh.
--
-- When enabled, on the first RefreshAccount after the 24 h cache has expired
-- (rolling TTL measured from the last check, not a UTC-day boundary), perform
-- ONE HTTPS GET against `api.github.com/repos/<repo>/releases/latest`, compare the latest tag_name
-- against this build's __VERSION_TAG__ literal, and surface a German status
-- line via MM.printStatus when a newer stable release is available.
--
-- Contract:
--   * At most ONE api.github.com request per rolling 24 h window (CACHE_TTL),
--     cached via LocalStorage.
--   * Pre-release tags (rc/beta/alpha/dev) are NEVER suggested as updates.
--   * Network failure is SILENT — never breaks a Refresh, never logs the
--     bearer token (uses no Bearer header here at all; it is an
--     unauthenticated REST call).
--   * Dev builds (__VERSION_TAG__ resolves to "DEV") suppress the check
--     entirely — no spurious "0.0 → 1.0.0" suggestions for local builds.
--   * Opt-in: without an explicit enable token (see _is_enabled) NO request
--     to api.github.com is ever made.
--   * The release URL shown to the user is accepted only if it points into
--     this project's GitHub repository (MM-C-12); otherwise the notice is
--     shown without a link.
--
-- tools/check_artifact.lua (egress gate) permits api.github.com.

do
  -- Full literal (not assembled from parts) so tools/check_artifact.lua can
  -- verify the host exactly.
  M_update.LATEST_RELEASE_URL =
    "https://api.github.com/repos/yves-vogl/moneymoney-paypal-pos-extension/releases/latest"
  M_update.CACHE_TTL       = 86400  -- 24 hours in seconds
  M_update.LOCALSTORAGE_K  = "update_check"

  -- Filled by entry.lua at module init based on the __VERSION_TAG__ literal.
  M_update.CURRENT_TAG     = nil

  -- ------------------------------------------------------------------------
  -- Pure helpers (testable without network)
  -- ------------------------------------------------------------------------

  -- Parse "v1.2.3" → {1, 2, 3}; non-matching → nil.
  -- Pre-release suffixes ("-rc.1", "-beta.2", "-dev") are REJECTED.
  function M_update._parse_tag(tag)
    if type(tag) ~= "string" then return nil end
    -- Strict: only v<int>.<int>.<int> with no trailing suffix.
    local maj, min, pat = tag:match("^v(%d+)%.(%d+)%.(%d+)$")
    if not maj then return nil end
    return {tonumber(maj), tonumber(min), tonumber(pat)}
  end

  -- Returns true iff `latest` is strictly newer than `current` semver-wise.
  function M_update._is_newer(current_tag, latest_tag)
    local c = M_update._parse_tag(current_tag)
    local l = M_update._parse_tag(latest_tag)
    if not c or not l then return false end
    if l[1] > c[1] then return true end
    if l[1] < c[1] then return false end
    if l[2] > c[2] then return true end
    if l[2] < c[2] then return false end
    return l[3] > c[3]
  end

  -- Returns true iff the user explicitly enabled the check via the optional
  -- credential field. nil / empty / anything else means DISABLED (opt-in).
  function M_update._is_enabled(opt_in_value)
    if type(opt_in_value) ~= "string" then return false end
    local lower = opt_in_value:lower():gsub("^%s+", ""):gsub("%s+$", "")
    return lower == "ein" or lower == "an" or lower == "on" or lower == "true"
      or lower == "1" or lower == "ja" or lower == "yes"
  end

  -- MM-C-12: the remote html_url is attacker-influenced data (GitHub API
  -- response, or the LocalStorage cache). Only URLs inside this project's
  -- repository are shown; everything else is dropped (notice without link).
  local URL_PREFIX = "^https://github%.com/yves%-vogl/moneymoney%-paypal%-pos%-extension/"
  function M_update._safe_url(url)
    if type(url) == "string" and url:match(URL_PREFIX) then return url end
    return ""
  end

  -- Builds the German notice; link-less variant when the url is not safe.
  function M_update._notice(latest_tag, current_tag, url)
    local safe = M_update._safe_url(url)
    if safe == "" then
      return string.format(M_i18n.t("update.available_nolink"), latest_tag, current_tag)
    end
    return string.format(M_i18n.t("update.available"), latest_tag, current_tag, safe)
  end

  -- ------------------------------------------------------------------------
  -- LocalStorage cache
  -- ------------------------------------------------------------------------

  function M_update._cache_read()
    if type(LocalStorage) ~= "table" then return nil end
    local entry = LocalStorage[M_update.LOCALSTORAGE_K]
    if type(entry) ~= "table" then return nil end
    return entry
  end

  function M_update._cache_write(entry)
    if type(LocalStorage) ~= "table" then return end
    LocalStorage[M_update.LOCALSTORAGE_K] = entry
  end

  function M_update._cache_is_fresh(entry, now_unix)
    if type(entry) ~= "table" then return false end
    local ts = tonumber(entry.checked_at)
    if not ts then return false end
    return (now_unix - ts) < M_update.CACHE_TTL
  end

  -- ------------------------------------------------------------------------
  -- Network — single GET against api.github.com/repos/.../releases/latest.
  -- Wrapped in pcall so any error (network, JSON, MM-API quirk) is silent.
  -- ------------------------------------------------------------------------

  function M_update._fetch_latest_tag()
    if type(Connection) ~= "function" then return nil end
    local conn = Connection()
    local ok_conn, content_or_err = pcall(function()
      return conn:request(
        "GET",
        M_update.LATEST_RELEASE_URL,
        nil,
        nil,
        {
          ["Accept"]               = "application/vnd.github+json",
          ["X-GitHub-Api-Version"] = "2022-11-28",
          ["User-Agent"]           = "moneymoney-paypal-pos-extension",
        }
      )
    end)
    if not ok_conn or type(content_or_err) ~= "string" then return nil end

    local ok_json, data = pcall(function()
      return JSON(content_or_err):dictionary()
    end)
    if not ok_json or type(data) ~= "table" then return nil end

    if data.prerelease == true or data.draft == true then return nil end
    local tag = data.tag_name
    if type(tag) ~= "string" then return nil end
    if not M_update._parse_tag(tag) then return nil end
    return tag, data.html_url
  end

  -- ------------------------------------------------------------------------
  -- Orchestration — called from RefreshAccount AFTER the data fetch succeeded.
  -- Returns either nil (no notice) or a formatted German status string ready
  -- for MM.printStatus.
  -- ------------------------------------------------------------------------

  function M_update.check(opts)
    opts = opts or {}
    local current_tag = opts.current_tag or M_update.CURRENT_TAG
    if type(current_tag) ~= "string" or current_tag == "DEV" then return nil end
    if not M_update._parse_tag(current_tag) then return nil end
    if not M_update._is_enabled(opts.opt_in) then return nil end

    local now = (type(opts.now_unix) == "number") and opts.now_unix or os.time()
    local entry = M_update._cache_read()

    -- Fresh cache: only emit a notice if the cache says an update is pending.
    if M_update._cache_is_fresh(entry, now) then
      if entry.latest_tag
        and M_update._is_newer(current_tag, entry.latest_tag) then
        return M_update._notice(entry.latest_tag, current_tag, entry.html_url)
      end
      return nil
    end

    -- Stale or absent cache: fetch fresh.
    local latest_tag, html_url
    if type(opts.fetch_override) == "function" then
      latest_tag, html_url = opts.fetch_override()
    else
      latest_tag, html_url = M_update._fetch_latest_tag()
    end

    if type(latest_tag) ~= "string" then
      -- Soft cache the failure so we do not hammer the API every refresh.
      M_update._cache_write({
        checked_at  = now,
        latest_tag  = entry and entry.latest_tag or nil,
        html_url    = entry and entry.html_url   or nil,
      })
      return nil
    end

    html_url = M_update._safe_url(html_url)
    M_update._cache_write({
      checked_at = now,
      latest_tag = latest_tag,
      html_url   = html_url,
    })

    if M_update._is_newer(current_tag, latest_tag) then
      return M_update._notice(latest_tag, current_tag, html_url)
    end
    return nil
  end
end
