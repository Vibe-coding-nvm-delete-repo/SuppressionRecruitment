-- Suppression Recruitment / SettingsScan.lua
-- Settings page "Scan": the level range and slice size, the send gap and warning numbers, and the three
-- behaviour switches. A number saves on Enter or when the page closes; Escape cancels.

local _, ns = ...
local S = ns.Settings
local Z = ZipUI
local ACCENT = { 0.36, 0.78, 1.00 }
local WHITE = { 0.9, 0.9, 0.9 }

local FLOOR = { minLevel = 1, maxLevel = 1, bandSize = 1, whoCapWarning = 1, replyGap = 0, rewhisperMinutes = 0, guildCooldownMinutes = 0 }
local CEIL = { minLevel = 200, maxLevel = 200 }

-- The new value for a field, or nil when it is not a number.
-- For minLevel/maxLevel, auto-matches the sibling bound so setting 60-60 works in either order.
local function checked(key, text)
  local raw = (tostring(text or "")):gsub("%s+", "")
  local v = tonumber(raw)
  if not v or v ~= v or v == math.huge or v == -math.huge then return nil end
  v = math.max(FLOOR[key] or 0, math.floor(v))
  if CEIL[key] then v = math.min(CEIL[key], v) end
  return v
end

local function addField(c, key, label, x, y)
  local l = S.Label(c.page, label, x, y + 4, WHITE)
  local e = Z.Edit(c.page, 54, 22)
  e:SetMaxLetters(7)
  e:SetPoint("LEFT", l, "RIGHT", 6, 0)
  local committing = false
  local function commit(self)
    if committing then return end
    committing = true
    local v = checked(key, self:GetText())
    local set = SuppressionRecruitmentDB.settings
    if v then
      if key == "minLevel" then
        local oldMin, oldMax = set.minLevel, set.maxLevel
        set.minLevel = v
        if set.maxLevel and v > set.maxLevel then set.maxLevel = v end
        if set.minLevel ~= oldMin or set.maxLevel ~= oldMax then
          ns.Print(string.format("Level range set to %d-%d.", set.minLevel, set.maxLevel or v))
        end
      elseif key == "maxLevel" then
        local oldMin, oldMax = set.minLevel, set.maxLevel
        set.maxLevel = v
        if set.minLevel and v < set.minLevel then set.minLevel = v end
        if set.minLevel ~= oldMin or set.maxLevel ~= oldMax then
          ns.Print(string.format("Level range set to %d-%d.", set.minLevel or v, set.maxLevel))
        end
      elseif v ~= set[key] then
        set[key] = v
        ns.Print(string.format("%s set to %d.", label, v))
      end
    end
    self:SetText(tostring(set[key]))
    if key == "minLevel" and c.fields and c.fields.maxLevel then c.fields.maxLevel:SetText(tostring(set.maxLevel)) end
    if key == "maxLevel" and c.fields and c.fields.minLevel then c.fields.minLevel:SetText(tostring(set.minLevel)) end
    self:ClearFocus()
    committing = false
    c.preview()
    ns.RefreshUI()
  end
  local function cancel(self)
    if committing then return end
    committing = true
    self:SetText(tostring(SuppressionRecruitmentDB.settings[key] or ""))
    self:ClearFocus()
    committing = false
  end
  e:SetScript("OnEscapePressed", cancel)
  e:SetScript("OnEnterPressed", commit)
  c.fields[key] = e
end

-- The level numbers are the only input for the scan plan; this line shows what they make.
local function slicePreview(c)
  local slices = ns.BuildSlices()
  if #slices == 0 then
    c.slicesPrev:SetText("|cffff8080No level range set.|r")
    return
  end
  local parts = {}
  for i = 1, math.min(#slices, 8) do parts[i] = string.format("%d-%d", slices[i][1], slices[i][2]) end
  local more = (#slices > 8) and string.format(", +%d more", #slices - 8) or ""
  c.slicesPrev:SetText(string.format("%d slices to scan:  %s%s", #slices, table.concat(parts, ", "), more))
end

local function addSwitch(c, label, key, y, after)
  local cb = Z.Check(c.page, label, function() return SuppressionRecruitmentDB.settings[key] end, function(v)
    SuppressionRecruitmentDB.settings[key] = v
    if after then after() end
  end)
  cb:SetPoint("TOPLEFT", c.page, "TOPLEFT", 0, -y)
  c.switches[#c.switches + 1] = cb
end

local function load(c)
  for key, e in pairs(c.fields) do e:SetText(tostring(SuppressionRecruitmentDB.settings[key] or "")) end
  for _, cb in ipairs(c.switches) do cb:Refresh() end
  c.preview()
end

-- Commit any number that was typed and then abandoned by closing the page, using the same validation as Enter.
local function commitTyped(c)
  local set = SuppressionRecruitmentDB.settings
  for key, e in pairs(c.fields) do
    if key ~= "minLevel" and key ~= "maxLevel" then
      local v = checked(key, e:GetText())
      if v then set[key] = v end
    end
  end
  local lo = c.fields.minLevel and checked("minLevel", c.fields.minLevel:GetText())
  local hi = c.fields.maxLevel and checked("maxLevel", c.fields.maxLevel:GetText())
  if lo then set.minLevel = lo end
  if hi then set.maxLevel = hi end
  if set.minLevel and set.maxLevel and set.minLevel > set.maxLevel then
    set.maxLevel = set.minLevel
  end
end

function ns.SettingsScan(page)
  local c = { page = page, fields = {}, switches = {} }
  c.preview = function() slicePreview(c) end
  S.Note(page, "Min and Max are the level range to scan. It is cut into slices small enough to stay under the per-query result cap.", 0, 0)
  addField(c, "minLevel", "Min level", 0, 40)
  addField(c, "maxLevel", "Max level", 180, 40)
  addField(c, "bandSize", "Slice size", 360, 40)
  c.slicesPrev = S.Note(page, "", 0, 76, 524, { 0.50, 0.85, 0.50 })
  S.Label(page, "Other", 0, 108, ACCENT)
  addField(c, "replyGap", "Send gap (seconds)", 0, 130)
  addField(c, "whoCapWarning", "Cap warning at", 190, 130)
  addField(c, "rewhisperMinutes", "Re-whisper (min)", 0, 160)
  addField(c, "guildCooldownMinutes", "Guild cooldown (min)", 190, 160)
  S.Label(page, "Behaviour", 0, 198, ACCENT)
  addSwitch(c, "Skip non-Latin names", "skipNonLatin", 220)
  addSwitch(c, "Skip friends, guildmates and party/raid members", "skipKnownPlayers", 246)
  addSwitch(c, "Skip guildless players", "skipGuildless", 272)
  addSwitch(c, "Skip players already in a guild (unguilded only)", "onlyGuildless", 298)
  addSwitch(c, "Auto-filter archive (auto-archive guilded players during /who)", "autoArchiveGuilded", 324, ns.RefreshUI)
  addSwitch(c, "Auto-archive anyone who is offline", "autoArchiveOffline", 350)
  addSwitch(c, "One-click send (off: the message loads into chat and you press Enter)", "oneClickSend", 376, ns.RefreshUI)
  S.Note(page, "Enter or closing the page saves a number; Escape cancels. Guild cooldown spaces out asks to the same guild (0 = off).", 0, 410)
  S.Add("scan", page, {
    Load = function() load(c) end, Refresh = c.preview, fields = c.fields,
    Hide = function() commitTyped(c) end,
  })
  return 454
end
