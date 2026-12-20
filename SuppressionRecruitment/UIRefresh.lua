-- Suppression Recruitment / UIRefresh.lua
-- Redraws the main window from the saved data: the scan panel, tabs, list, detail pane and bottom bar.

local ADDON, ns = ...

local W = ns.W
local WithIcon, Sanitize, RenderChips = W.WithIcon, W.Sanitize, W.RenderChips

local DIR_TAG = {
  ["in"]  = "|cff7fe07fthem|r",
  ["out"] = "|cffffd080you|r",
  ["sys"] = "|cffff8080server|r",
}

-- Only the message body is user data, so only it gets sanitised. Running a
-- whole line through Sanitize doubles the pipes in our own colour codes and
-- prints them as raw markup instead of colouring anything.
local function HistoryLines(contact, stampFormat)
  local lines = {}
  local history = (contact and contact.history) or {}
  for _, h in ipairs(history) do
    local stamp = (date and date(stampFormat, h.t)) or ""
    local tag = DIR_TAG[h.dir] or DIR_TAG.sys
    lines[#lines + 1] = string.format("[%s] %s  %s", stamp, tag, Sanitize(h.text))
  end
  return lines
end
W.HistoryLines = HistoryLines

-- What to tell the player to do next. The scan is one query per click by
-- necessity, so the window has to say what the next click will actually do.
local EMPTY_TEXT = {
  queued    = "Nothing scanned yet.\n\n1. Tick one or more zones with the Zones button above.\n2. Click Scan next slice.\n\nOne click runs one /who query - the client does not allow more than that. When a zone is done the scan moves on to the next one you ticked.",
  contacted = "Nobody contacted yet.\n\nClick send next to a name in Queued (or select it and click Send whisper).",
  replied   = "No replies yet.\n\nIncoming whispers land here automatically and get a 'new' marker.",
  funded    = "Nobody recruited yet.\n\nClick Recruited on a contact card (or auto-detected when they join the guild).",
  declined  = "Nobody has said no yet.\n\n'Not interested' moves people here, and they are never re-queued.",
  archived  = "Nothing archived yet.",
  blocked   = "Nobody blocked.",
}

-- The last scan's result while it is still fresh, or nil.
local function LastScanHint()
  local ls = ns.lastScan
  if ls and ls.at and (time() - ls.at) <= 30 then
    local extra = ""
    if ls.autoArchived and ls.autoArchived > 0 then
      extra = extra .. string.format(", %d auto-archived", ls.autoArchived)
    end
    if ls.skipped and ls.skipped > 0 then
      extra = extra .. string.format(", %d skipped", ls.skipped)
    end
    return string.format("Last scan: %d result(s), %d new%s.",
      ls.total or 0, ls.added or 0, extra)
  end
end

-- The panel above already says what the next scan will do, so this line is
-- free to report state rather than repeat it.
local function ComputeHint(counts)
  if ns.scan and ns.scan.busy then
    return "Waiting on the server for the query..."
  end

  if #(ns.SelectedZones()) == 0 then
    return "No zones ticked. Click Zones above and tick where to scan."
  end

  local scanned = LastScanHint()
  if scanned then return scanned end

  if ((counts or {}).queued or 0) > 0 then
    if SuppressionRecruitmentDB.settings.oneClickSend then
      return "Click send next to a name. One click, one whisper."
    end
    return "Click whisper next to a name to load the message, then press Enter."
  end

  return "Ready. The panel above shows what the next scan will do."
end

-- At a mailbox the hint line is about mail: postage, what the gold pays
-- for, and how the last mail went. Built from safe parts, so not sanitised.
local function MailHint()
  if not (ns.MailMode and ns.MailMode()) then return nil end
  local parts = {}
  if ns.mail.pending then
    parts[#parts + 1] = "|cffffd100Sending...|r"
  elseif ns.mail.lastResult then
    parts[#parts + 1] = ns.mail.lastResult
  else
    parts[#parts + 1] = "|cffffd100Mailbox open:|r Mail next sends the mail template to the top of Queued."
  end
  parts[#parts + 1] = string.format("|cff8f8f96postage %s, gold for %d more|r",
    ns.Coins(ns.MailPostage()), ns.MailsAffordable())
  return table.concat(parts, "   ")
end

-- Callers can fire this as often as they like: the real redraw happens once on
-- the next frame. Whisper events arrive in bursts (send, status change, reply)
-- and this collapses them into a single pass.
function ns.RefreshUI()
  if ns.refreshQueued then return end
  ns.refreshQueued = true
  local scheduled = false
  if C_Timer and C_Timer.After then
    -- Guarded: if scheduling throws, the flag must not be left set or every
    -- later redraw would be silently dropped for the rest of the session.
    scheduled = pcall(C_Timer.After, 0, function()
      if not ns.refreshQueued then return end   -- already drawn by FlushUI
      ns.refreshQueued = false
      ns.RefreshUINow()
    end)
  end
  if not scheduled then
    ns.refreshQueued = false
    ns.RefreshUINow()
  end
end

-- Draws a pending redraw right now, in the frame of the click that caused it.
function ns.FlushUI()
  if not ns.refreshQueued then return end
  ns.refreshQueued = false
  ns.RefreshUINow()
end

local function PaintPopout()
  local p = ns.UI.popout
  if p and p:IsShown() and p.contact then
    if SuppressionRecruitmentDB.contacts[p.contact.key] then
      ns.UI.ShowPopout(p.contact)
    else
      p:Hide()
    end
  end
end

local function PaintZones(f)
  local zones = ns.SelectedZones()
  local citySig = table.concat(zones, "\1") .. "\2" .. tostring(ns.GetSelectedCity())
  if f.citySig ~= citySig then
    f.citySig = citySig
    local label
    if #zones == 0 then
      label = "|cffff8080No zones ticked - click to pick|r"
    else
      local shown = {}
      for i = 1, math.min(#zones, 3) do shown[i] = Sanitize(zones[i]) end
      label = string.format("|cffffd100%d zone%s|r: %s%s", #zones, #zones == 1 and "" or "s",
        table.concat(shown, ", "), #zones > 3 and string.format(" +%d", #zones - 3) or "")
    end
    f.cityDrop.label:SetText(WithIcon("zones", label))
    f.cityDrop:Refresh()
  end
  if #zones > 1 then f.nextZoneBtn:Enable() else f.nextZoneBtn:Disable() end
end

-- The class picker's button text (only rebuilt when the picks change).
local function PaintClass(f)
  f.classDrop:SetPicked()
end

local function PaintPlan(f)
  local done = ns.ScanProgress()
  local slices = ns.BuildSlices()
  local planSig = tostring(f.scanPanel:GetWidth()) .. "|" .. done .. "|" .. #slices
  for i = 1, #slices do
    planSig = planSig .. "|" .. slices[i][1] .. "-" .. slices[i][2]
  end
  if f.scanPanel.planSig ~= planSig then
    f.scanPanel.planSig = planSig
    RenderChips(f.scanPanel, slices, done, done + 1)
  end
  f.nextText:SetText(ns.NextStepText())
end

local function PaintTabs(f, counts)
  for i, tab in ipairs(ns.TABS) do
    local b = f.tabButtons[i]
    if b then
      local n = counts[tab.id] or 0
      b:SetLabel(ns.StatusText(tab.id, n > 0 and (tab.label .. " " .. n) or tab.label))
      local on = (tab.id == f.activeTab)
      b.activeTab = on
      if b.SetBackdropColor then
        if on then
          b:SetBackdropColor(0.22, 0.17, 0.09, 1)
          if b.SetBackdropBorderColor then b:SetBackdropBorderColor(0.82, 0.66, 0.30, 0.95) end
        else
          b:SetBackdropColor(0.12, 0.10, 0.07, 0.95)
          if b.SetBackdropBorderColor then b:SetBackdropBorderColor(0.42, 0.34, 0.19, 0.55) end
        end
      end
    end
  end
end

local function PaintTeamPane(f)
  local pane = f.teamPane
  if not pane or not pane.body then return end
  local log = (ns.TeamLog and ns.TeamLog()) or {}
  if #log == 0 then
    pane.body:SetText("|cff9a9a9aNo team recruitment events yet.\nEvents sync automatically across guild officers running Suppression Recruitment (prefix SUPRECRUIT, GUILD channel only).|r", 2, false)
    return
  end
  local ACTION_COLOR = {
    invited = "5cc8ff",
    recruited = "ffd100",
    joined = "7fe07f",
    whispered = "d8d8dc",
  }
  local lines = {}
  for i = 1, #log do
    local e = log[i]
    local stamp = (date and e.ts and date("%Y-%m-%d %H:%M", e.ts)) or tostring(e.ts or "")
    local hex = ACTION_COLOR[e.action] or "d8d8dc"
    local details = {}
    if e.level then details[#details + 1] = "Lvl " .. tostring(e.level) end
    if e.classToken then details[#details + 1] = tostring(e.classToken) end
    if e.guild and e.guild ~= "" then details[#details + 1] = "<" .. tostring(e.guild) .. ">" end
    lines[#lines + 1] = string.format("%-16s  %-14s  %-14s  |cff%s%-10s|r  %s",
      stamp,
      Sanitize(tostring(e.actor or "?")),
      Sanitize(tostring(e.target or "?")),
      hex,
      tostring(e.action or "?"),
      Sanitize(table.concat(details, " ")))
  end
  pane.body:SetText(table.concat(lines, "\n"), #lines, false)
end

-- The Stats/Team tabs swap the list and card for their own panes; any other tab brings them back.
local function ShowTabBody(f)
  local stats = f.activeTab == "stats"
  local team  = f.activeTab == "team"
  local showList = not stats and not team
  if f.searchBar then f.searchBar:SetShown(showList) end
  f.list:SetShown(showList)
  f.detail:SetShown(showList)
  f.statsPane:SetShown(stats)
  if f.teamPane then f.teamPane:SetShown(team) end
  if f.statsTab then
    f.statsTab.activeTab = stats
    if f.statsTab.SetBackdropColor then
      if stats then
        f.statsTab:SetBackdropColor(0.22, 0.17, 0.09, 1)
        if f.statsTab.SetBackdropBorderColor then f.statsTab:SetBackdropBorderColor(0.82, 0.66, 0.30, 0.95) end
      else
        f.statsTab:SetBackdropColor(0.12, 0.10, 0.07, 0.95)
        if f.statsTab.SetBackdropBorderColor then f.statsTab:SetBackdropBorderColor(0.42, 0.34, 0.19, 0.55) end
      end
    end
  end
  if f.teamTab then
    f.teamTab.activeTab = team
    if f.teamTab.SetBackdropColor then
      if team then
        f.teamTab:SetBackdropColor(0.22, 0.17, 0.09, 1)
        if f.teamTab.SetBackdropBorderColor then f.teamTab:SetBackdropBorderColor(0.82, 0.66, 0.30, 0.95) end
      else
        f.teamTab:SetBackdropColor(0.12, 0.10, 0.07, 0.95)
        if f.teamTab.SetBackdropBorderColor then f.teamTab:SetBackdropBorderColor(0.42, 0.34, 0.19, 0.55) end
      end
    end
  end
  return stats, team
end

local function PaintGphBadge(f)
  if not f.gphBtn or not ns.Stats then return end
  local st = ns.Stats()
  local fn = st and st.funnel or {}
  local rec = tonumber(fn.funded) or 0
  local asked = tonumber(fn.asked) or 0
  local text
  if asked > 0 then
    text = WithIcon("gph", string.format("|cffe8c266Recruited: %d (%.0f%%)|r", rec, rec / asked * 100))
  else
    text = WithIcon("gph", string.format("|cffe8c266Recruited: %d|r", rec))
  end
  f.gphBtn.text:SetText(text)
end
ns.PaintGphBadge = PaintGphBadge

local function PaintCopilotButton(f)
  if not f.copilotBtn then return end
  local on = ns.IsChatLogOn and ns.IsChatLogOn() or false
  f.copilotBtn.activeTab = on
  f.copilotBtn:SetLabel(on and "|cff7fe07fAI Log: ON|r" or "|cff5cc8ffAI Copilot|r")
  if f.copilotBtn.SetBackdropColor then
    if on then f.copilotBtn:SetBackdropColor(0.14, 0.34, 0.20, 1)
    else f.copilotBtn:SetBackdropColor(0.12, 0.12, 0.14, 0.95) end
  end
end

local function PaintLevelInputs(f)
  if f.minLvlBox and not (f.minLvlBox.HasFocus and f.minLvlBox:HasFocus()) then
    local want = tostring(SuppressionRecruitmentDB.settings.minLevel or 1)
    if f.minLvlBox:GetText() ~= want then f.minLvlBox:SetText(want) end
  end
  if f.maxLvlBox and not (f.maxLvlBox.HasFocus and f.maxLvlBox:HasFocus()) then
    local want = tostring(SuppressionRecruitmentDB.settings.maxLevel or 60)
    if f.maxLvlBox:GetText() ~= want then f.maxLvlBox:SetText(want) end
  end
end

local function PaintFilterBar(f)
  if f.needsReplyBtn then
    local nr = ns.NeedsReplyCount and ns.NeedsReplyCount() or 0
    local on = f.listFilters and f.listFilters.needsReply
    local lbl = nr > 0 and string.format("|cff7fe07fReply (%d)|r", nr) or "Needs Reply"
    f.needsReplyBtn:SetLabel(WithIcon("reply", lbl))
    f.needsReplyBtn.activeTab = on
    if f.needsReplyBtn.SetBackdropColor then
      if on then f.needsReplyBtn:SetBackdropColor(0.14, 0.34, 0.20, 1)
      else f.needsReplyBtn:SetBackdropColor(0.12, 0.12, 0.14, 0.95) end
    end
  end
  if f.hasGuildBtn then
    local gf = (f.listFilters and f.listFilters.guildFilter) or "all"
    local on = gf ~= "all"
    local lbl = gf == "guildless" and "|cff7fe07fGuild: none|r"
      or gf == "guilded" and "|cff5cc8ffGuild: in guild|r"
      or "Guild: all"
    f.hasGuildBtn:SetLabel(WithIcon("guild", lbl))
    f.hasGuildBtn.activeTab = on
    if f.hasGuildBtn.SetBackdropColor then
      if gf == "guildless" then f.hasGuildBtn:SetBackdropColor(0.14, 0.34, 0.20, 1)
      elseif gf == "guilded" then f.hasGuildBtn:SetBackdropColor(0.16, 0.30, 0.40, 1)
      else f.hasGuildBtn:SetBackdropColor(0.12, 0.12, 0.14, 0.95) end
    end
  end
end

local function PaintList(f)
  local active = f.activeTab or ns.STATUS.QUEUED
  local listData = ns.FilteredList and ns.FilteredList(active, f.searchQuery, f.listFilters) or ns.SortedList(active)
  local adv = f.advance
  if adv then
    local cur = ns.activeContact
    if not cur or cur.key ~= adv.key or adv.tab ~= active or GetTime() > adv.untilT then
      f.advance = nil
    elseif cur.status ~= active then
      f.advance = nil
      local nextC = listData[math.min(adv.idx, #listData)]
      ns.activeContact = nextC
      if nextC and ns.unread then ns.unread[nextC.key] = nil end
    end
  end
  local hasFilter = (f.searchQuery and f.searchQuery ~= "")
    or (f.listFilters and (f.listFilters.needsReply or (f.listFilters.guildFilter and f.listFilters.guildFilter ~= "all")))
  f.list:SetEmptyText(hasFilter and "No contacts match the current search/filter." or (EMPTY_TEXT[active] or "Nothing here yet."))
  f.list:SetData(listData)
  if ns.activeContact then f.list:Select(ns.activeContact.key) end
end

local function ContactMeta(c)
  local bits = {}
  if c.level then bits[#bits + 1] = "Lvl " .. tostring(c.level) end
  if c.race  then bits[#bits + 1] = tostring(c.race) end
  if c.class then bits[#bits + 1] = tostring(c.class) end
  if c.guild and c.guild ~= "" then bits[#bits + 1] = "<" .. tostring(c.guild) .. ">" end
  if c.zone  then bits[#bits + 1] = tostring(c.zone) end
  if c.attempts and c.attempts > 0 then bits[#bits + 1] = "asks: " .. tostring(c.attempts) end
  if (c.goldIn or 0) > 0 and ns.Coins then bits[#bits + 1] = "gold: " .. ns.Coins(c.goldIn) end
  if (c.itemsIn or 0) > 0 then bits[#bits + 1] = "items: " .. tostring(c.itemsIn) end
  -- an open Copperline offer to this seller (asked from the auction house): the item and the price
  local cl = rawget(_G, "CopperlineAPI")
  local offer = type(cl) == "table" and type(cl.OfferText) == "function" and cl.OfferText(c.name)
  if type(offer) == "string" and offer ~= "" then bits[#bits + 1] = offer end
  return Sanitize(table.concat(bits, "   "))
end

local function PaintContact(f, c)
  local lvlTxt = c.level and ("   |cff8f8f96" .. tostring(c.level) .. "|r") or ""
  f.detail.name:SetText(ns.ClassHexFor(c) .. Sanitize(c.name or "?") .. "|r" .. lvlTxt)
  f.detail.meta:SetText(ContactMeta(c))

  -- Rebuilding this string is the priciest thing in the redraw, and it only
  -- changes when the conversation does.
  local hist = c.history or {}
  local hsig = table.concat({
    c.key, tostring(#hist), tostring(c.histVer or 0),
  }, "|")
  if f.histSig ~= hsig then
    f.histSig = hsig
    local lines = HistoryLines(c, "%H:%M")
    if #lines == 0 then
      lines[1] = "|cff9a9a9aNo messages recorded for this contact yet.|r\n" ..
                 "|cff9a9a9aWhispers are only captured while the addon is loaded, so a reply that arrived before a reload will not appear here.|r"
    end
    f.detail.history:SetText(table.concat(lines, "\n"), #lines, #lines > 0)
  end
  f.detail.status:SetText(c.status and ns.StatusText(c.status) or "")
  local talked = c.status == ns.STATUS.REPLIED or c.status == ns.STATUS.FUNDED
  f.detail.inviteBtn:SetShown(talked)
  f.detail.friendBtn:SetShown(talked)
  if f.detail.guildInviteBtn then
    local canInv = ns.CanGuildInviteNow and ns.CanGuildInviteNow()
    f.detail.guildInviteBtn:Show()
    if canInv then f.detail.guildInviteBtn:Enable() else f.detail.guildInviteBtn:Disable() end
  end
end

local function PaintNoContact(f)
  f.detail.inviteBtn:Hide()
  f.detail.friendBtn:Hide()
  if f.detail.guildInviteBtn then
    f.detail.guildInviteBtn:Show()
    f.detail.guildInviteBtn:Disable()
  end
  f.detail.name:SetText("No contact selected")
  f.detail.meta:SetText("")
  if f.histSig ~= nil then
    f.histSig = nil
    f.detail.history:SetText("")
  end
  f.detail.status:SetText("")
end

-- The counters line and the Pause button. Returns true while combat blocks the buttons.
local function PaintStatusLine(f, counts)
  local unlock = SuppressionRecruitmentDB.paused and "|cffff6060PAUSED|r   " or ""
  local blockedNow = ns.inCombat or (InCombatLockdown and InCombatLockdown())
  local combat = blockedNow and "|cffff6060in combat|r   " or ""
  local function Count(id, word)
    return ns.StatusText(id, string.format("%s %d", word, counts[id] or 0))
  end
  f.status:SetText(string.format("%s%s%s   %s   %s   %s",
    unlock, combat, Count("queued", "queued"), Count("contacted", "contacted"),
    Count("replied", "replied"), Count("funded", "recruited")))
  f.pauseBtn:SetLabel(SuppressionRecruitmentDB.paused and "|cff7fe07fResume|r" or "Pause")
  return blockedNow
end

local function PaintModeButton(f, mailing)
  if mailing then
    f.modeBtn:SetLabel(WithIcon("mail", "|cffffd100Sending: mail|r"))
  elseif ns.mail and ns.mail.open then
    f.modeBtn:SetLabel(WithIcon("whisper", "Whispers - click for mail"))
  else
    f.modeBtn:SetLabel(WithIcon("whisper", "|cff5cc8ffSending: whispers|r"))
  end
end

local function PaintAutoButton(f, mailing)
  local left
  if mailing then
    left = select(2, ns.NextToMail())
  else
    left = select(2, ns.NextToSend())
  end
  local busyMail = mailing and ns.mail.pending ~= nil
  local btn = f.autoBtn
  if SuppressionRecruitmentDB.paused then
    btn.ctaMode = "paused"
    btn:SetLabel(WithIcon(mailing and "automail" or "auto", "|cffff9a8aPAUSED - Click Resume|r"))
    if btn.SetBackdropColor then btn:SetBackdropColor(0.28, 0.11, 0.10, 0.95) end
    if btn.SetBackdropBorderColor then btn:SetBackdropBorderColor(0.75, 0.32, 0.28, 0.95) end
  elseif mailing then
    btn.ctaMode = left == 0 and "empty" or "mail"
    btn:SetLabel(WithIcon("automail", busyMail and "|cffe8c266SENDING MAIL...|r"
      or string.format("|cffffe29aMAIL NEXT (%d)|r", left)))
    if btn.SetBackdropColor then
      if left == 0 then btn:SetBackdropColor(0.11, 0.09, 0.06, 0.90)
      else btn:SetBackdropColor(0.28, 0.21, 0.09, 0.98) end
    end
    if btn.SetBackdropBorderColor then
      if left == 0 then btn:SetBackdropBorderColor(0.42, 0.34, 0.19, 0.45)
      else btn:SetBackdropBorderColor(0.82, 0.66, 0.30, 0.95) end
    end
  else
    btn.ctaMode = left == 0 and "empty" or "whisper"
    btn:SetLabel(WithIcon("auto", string.format("|cffffe29aAUTO SEND NEXT (%d)|r", left)))
    if btn.SetBackdropColor then
      if left == 0 then btn:SetBackdropColor(0.11, 0.09, 0.06, 0.90)
      else btn:SetBackdropColor(0.26, 0.20, 0.09, 0.98) end
    end
    if btn.SetBackdropBorderColor then
      if left == 0 then btn:SetBackdropBorderColor(0.42, 0.34, 0.19, 0.45)
      else btn:SetBackdropBorderColor(0.82, 0.66, 0.30, 0.95) end
    end
  end
  if SuppressionRecruitmentDB.paused or left == 0 or busyMail then btn:Disable() else btn:Enable() end
end

-- Whisper or mail decides the mode, Auto and send buttons.
local function PaintSendButtons(f)
  local mailing = ns.MailMode and ns.MailMode()
  PaintModeButton(f, mailing)
  PaintAutoButton(f, mailing)
  if mailing then
    f.detail.sendBtn:SetLabel(WithIcon("mail", "Send mail"))
  else
    f.detail.sendBtn:SetLabel(WithIcon("whisper",
      SuppressionRecruitmentDB.settings.oneClickSend and "Send whisper" or "Load whisper"))
  end
end

local function PaintEnabled(f, blockedNow, hasContact)
  -- The scan button reports what it is doing right now
  local busy = ns.scan and ns.scan.busy
  f.scanBtn:SetLabel(WithIcon("scan", busy and "Waiting..." or "Scan next slice"))
  if blockedNow or busy then f.scanBtn:Disable() else f.scanBtn:Enable() end

  if blockedNow then
    f.resetBtn:Disable(); f.addZone:Disable(); f.nextZoneBtn:Disable()
    f.detail.reply:Disable(); f.detail.sendReply:Disable(); f.detail.sendBtn:Disable()
  else
    f.resetBtn:Enable(); f.addZone:Enable()
    if hasContact then
      f.detail.reply:Enable(); f.detail.sendReply:Enable(); f.detail.sendBtn:Enable()
    else
      f.detail.reply:Disable(); f.detail.sendReply:Disable(); f.detail.sendBtn:Disable()
    end
  end
end

function ns.RefreshUINow()
  PaintPopout()

  local f = ns.UI.frame
  if not f or not f:IsShown() then return end

  PaintGphBadge(f)
  PaintCopilotButton(f)
  PaintZones(f)
  PaintLevelInputs(f)
  PaintClass(f)
  PaintPlan(f)
  if f.autoArchiveChk and f.autoArchiveChk.Refresh then f.autoArchiveChk:Refresh() end

  local counts = ns.Counts()
  PaintTabs(f, counts)
  local statsOn, teamOn = ShowTabBody(f)
  if statsOn then W.PaintStats(f)
  elseif teamOn then PaintTeamPane(f)
  else PaintFilterBar(f); PaintList(f) end

  local c = ns.activeContact
  local hasContact = c and SuppressionRecruitmentDB.contacts[c.key]
  if statsOn or teamOn then
    -- nothing to paint on the card while it is hidden
  elseif hasContact then PaintContact(f, c) else PaintNoContact(f) end

  local blockedNow = PaintStatusLine(f, counts)
  PaintSendButtons(f)

  -- Keep the settings pages honest while they sit open beside this window.
  local st = ns.UI.settings
  if st and st:IsShown() then st:Refresh() end

  -- What to do next, spelled out, so the flow is never a guess
  f.hint:SetText(MailHint() or Sanitize(ComputeHint(counts)))

  PaintEnabled(f, blockedNow, hasContact)
  -- Quick messages stay live with nobody open: the chat box may be their target.
  W.PaintQuick(f, not blockedNow)
  if W.PaintSmartBar then
    W.PaintSmartBar(f, (not statsOn and hasContact) and c or nil, not blockedNow)
  end
end
