-- Regression tests for GitHub issues #1-#9 (red-first).

local function eq(name, got, want)
  check(name .. (got == want and "" or (" (got " .. tostring(got) .. ", want " .. tostring(want) .. ")")), got == want)
end
local function has(name, hay, needle)
  local s = tostring(hay or "")
  check(name .. (s:find(needle, 1, true) and "" or (" (missing '" .. needle .. "' in '" .. s .. "')")),
    s:find(needle, 1, true) ~= nil)
end

-- Issue #7: Scan 10s stale lockout removed; late WHO_LIST_UPDATE for timed-out scan still harvested;
-- starting a new scan clears lateScan; timed-out online check never auto-archives on a late WHO_LIST_UPDATE.
Reset()
local timerCb
C_Timer = { After = function(_, fn) timerCb = fn end }
SuppressionRecruitmentDB.selectedCity = "Ironforge"
SuppressionRecruitmentDB.zoneSel = { Ironforge = true }
SuppressionRecruitmentDB.settings.minLevel = 60
SuppressionRecruitmentDB.settings.maxLevel = 60
PRINTS = {}
NS.ScanNextSlice()
check("scan starts busy", NS.scan.busy == true and timerCb ~= nil)
timerCb() -- 6s timeout
check("watchdog frees busy flag", NS.scan.busy == false)
local whoRows = { { fullName = "Late Druid", level = 60, classStr = "Druid", classFile = "DRUID", area = "Ironforge" } }
C_FriendList.GetNumWhoResults = function() return #whoRows, #whoRows end
C_FriendList.GetWhoInfo = function(i) return whoRows[i] end
Fire("WHO_LIST_UPDATE")
check("late WHO_LIST_UPDATE after timeout harvests matching Late Druid", NS.FindContact("Late Druid") ~= nil)
check("late reply does not falsely advance slice progress", NS.GetProgress("Ironforge") == 0)

-- Timeout -> manual /who for a different zone/level MUST NOT be harvested as lateScan
Reset()
timerCb = nil
C_Timer = { After = function(_, fn) timerCb = fn end }
SuppressionRecruitmentDB.selectedCity = "Ironforge"
SuppressionRecruitmentDB.zoneSel = { Ironforge = true }
SuppressionRecruitmentDB.settings.minLevel = 60
SuppressionRecruitmentDB.settings.maxLevel = 60
NS.ScanNextSlice()
timerCb()
whoRows = { { fullName = "WrongZone Guy", level = 12, classStr = "Mage", classFile = "MAGE", area = "Elwynn Forest" } }
C_FriendList.GetNumWhoResults = function() return #whoRows, #whoRows end
C_FriendList.GetWhoInfo = function(i) return whoRows[i] end
Fire("WHO_LIST_UPDATE")
check("mismatched manual /who after timeout is NOT harvested", NS.FindContact("WrongZone Guy") == nil)
check("mismatched manual /who does NOT advance slice progress", NS.GetProgress("Ironforge") == 0)

-- Timeout -> immediate rescan (slice B) -> mismatched late reply from A MUST NOT cancel B's watchdog or credit B
Reset()
timerCb = nil
C_Timer = { After = function(_, fn) timerCb = fn end }
SuppressionRecruitmentDB.selectedCity = "Ironforge"
SuppressionRecruitmentDB.zoneSel = { Ironforge = true }
SuppressionRecruitmentDB.settings.minLevel = 1
SuppressionRecruitmentDB.settings.maxLevel = 10
SuppressionRecruitmentDB.settings.bandSize = 5
NS.ScanNextSlice() -- slice 1: Ironforge 1-5
timerCb()
SENT_WHO = nil
NS.SetProgress("Ironforge", 1)
NS.ScanNextSlice() -- slice 2: Ironforge 6-10
check("ScanNextSlice runs immediately after timeout without 10s lockout", SENT_WHO == 'z-"Ironforge" 6-10' and NS.scan.busy == true)
whoRows = { { fullName = "Stale Lowbie", level = 3, classStr = "Mage", classFile = "MAGE", area = "Ironforge" } }
C_FriendList.GetNumWhoResults = function() return #whoRows, #whoRows end
C_FriendList.GetWhoInfo = function(i) return whoRows[i] end
Fire("WHO_LIST_UPDATE")
check("mismatched late reply does NOT hijack active slice 2", NS.scan.busy == true and NS.GetProgress("Ironforge") == 1 and NS.FindContact("Stale Lowbie") == nil)
whoRows = { { fullName = "Real SliceTwo", level = 8, classStr = "Mage", classFile = "MAGE", area = "Ironforge" } }
Fire("WHO_LIST_UPDATE")
check("real reply for slice 2 is harvested and advances progress", NS.scan.busy == false and NS.GetProgress("Ironforge") == 2 and NS.FindContact("Real SliceTwo") ~= nil)

-- Round 2 interleaving tests: empty late reply, 12s late reply, mixed-row reply, check->scan hijack, scan->check hijack
Reset()
timerCb = nil
C_Timer = { After = function(_, fn) timerCb = fn end }
SuppressionRecruitmentDB.selectedCity = "Ironforge"
SuppressionRecruitmentDB.zoneSel = { Ironforge = true }
SuppressionRecruitmentDB.settings.minLevel = 1
SuppressionRecruitmentDB.settings.maxLevel = 10
SuppressionRecruitmentDB.settings.bandSize = 5
NS.ScanNextSlice()
timerCb()
NOW = NOW + 12 -- 12s after timeout (still inside 15s LATE_WINDOW)
NS.SetProgress("Ironforge", 1)
NS.ScanNextSlice() -- slice 2: Ironforge 6-10
whoRows = {}
C_FriendList.GetNumWhoResults = function() return 0, 0 end
Fire("WHO_LIST_UPDATE")
check("empty late reply inside 15s window does NOT hijack active slice 2", NS.scan.busy == true and NS.GetProgress("Ironforge") == 1)
whoRows = {
  { fullName = "RowOne Matches", level = 8, classStr = "Mage", classFile = "MAGE", area = "Ironforge" },
  { fullName = "RowTwo Wrong",   level = 2, classStr = "Mage", classFile = "MAGE", area = "Elwynn Forest" },
}
C_FriendList.GetNumWhoResults = function() return #whoRows, #whoRows end
C_FriendList.GetWhoInfo = function(i) return whoRows[i] end
Fire("WHO_LIST_UPDATE")
check("mixed-row reply (row 1 matches, row 2 mismatches) does NOT hijack active slice 2", NS.scan.busy == true and NS.GetProgress("Ironforge") == 1 and NS.FindContact("RowOne Matches") == nil)

-- Timed-out CheckContact followed by immediate scan: mismatched reply must NOT hijack scan
Reset()
timerCb = nil
C_Timer = { After = function(_, fn) timerCb = fn end }
SuppressionRecruitmentDB.selectedCity = "Ironforge"
SuppressionRecruitmentDB.zoneSel = { Ironforge = true }
SuppressionRecruitmentDB.settings.minLevel = 60
SuppressionRecruitmentDB.settings.maxLevel = 60
NS.EnsureContact("TargetChk", { level = 15 })
NS.CheckContact(NS.FindContact("TargetChk"))
timerCb() -- check times out -> sets lastTimedOutAt
NS.ScanNextSlice() -- scan Ironforge 60-60
whoRows = { { fullName = "TargetChk", level = 15, classStr = "Rogue", classFile = "ROGUE", area = "Elwynn Forest" } }
C_FriendList.GetNumWhoResults = function() return #whoRows, #whoRows end
C_FriendList.GetWhoInfo = function(i) return whoRows[i] end
Fire("WHO_LIST_UPDATE")
check("late CheckContact reply does NOT hijack active scan", NS.scan.busy == true and NS.GetProgress("Ironforge") == 0)

-- Timed-out scan followed by immediate CheckContact: unrelated reply must NOT cancel check watchdog
Reset()
timerCb = nil
C_Timer = { After = function(_, fn) timerCb = fn end }
SuppressionRecruitmentDB.selectedCity = "Ironforge"
SuppressionRecruitmentDB.zoneSel = { Ironforge = true }
SuppressionRecruitmentDB.settings.minLevel = 60
SuppressionRecruitmentDB.settings.maxLevel = 60
NS.ScanNextSlice()
timerCb() -- scan times out -> sets lastTimedOutAt
NS.EnsureContact("Wanted", { level = 60 })
NS.CheckContact(NS.FindContact("Wanted"))
whoRows = { { fullName = "Unrelated", level = 60, classStr = "Druid", classFile = "DRUID", area = "Ironforge" } }
C_FriendList.GetNumWhoResults = function() return #whoRows, #whoRows end
C_FriendList.GetWhoInfo = function(i) return whoRows[i] end
Fire("WHO_LIST_UPDATE")
check("unrelated late scan reply does NOT cancel active CheckContact watchdog", NS.scan.busy == true and NS.CheckState(NS.FindContact("Wanted").key) == "pending")

-- Starting a new scan discards stale lateScan so manual /who isn't harvested after clearing
Reset()
timerCb = nil
C_Timer = { After = function(_, fn) timerCb = fn end }
NS.EnsureContact("CheckMe", { level = 60 })
local cm = NS.FindContact("CheckMe")
NS.CheckContact(cm)
timerCb()
check("CheckContact can retry immediately after timeout without 10s lockout", NS.CheckContact(cm) == true)
-- Timeout the check and fire a WHO_LIST_UPDATE: must NOT auto-archive CheckMe offline!
timerCb()
whoRows = {}
C_FriendList.GetNumWhoResults = function() return 0, 0 end
Fire("WHO_LIST_UPDATE")
check("late WHO_LIST_UPDATE after timed-out CheckContact never archives contact offline", cm.status == NS.STATUS.QUEUED)

-- Issue #1: GetBottom() non-number safety in UIClasses, UIZones, UIWidgets
Reset()
SuppressionRecruitmentFrame:Show()
NS.RefreshUINow()
local okC, errC = pcall(function() SuppressionRecruitmentFrame.classDrop.scripts.OnClick(SuppressionRecruitmentFrame.classDrop) end)
local okZ, errZ = pcall(function() SuppressionRecruitmentFrame.cityDrop.scripts.OnClick(SuppressionRecruitmentFrame.cityDrop) end)
local dd = NS.UI.Dropdown(SuppressionRecruitmentFrame, 120, function() end)
local okW, errW = pcall(function() dd.scripts.OnClick(dd) end)
check("class picker handles non-numeric GetBottom without crashing", okC)
check("zone picker handles non-numeric GetBottom without crashing", okZ)
check("dropdown widget handles non-numeric GetBottom without crashing", okW)

-- Issue #2: UIQuick shows every shown quick message button (no silent MAX_ROWS=3 hiding)
Reset()
SuppressionRecruitmentFrame:Show()
NS.RefreshUINow()
local shownBtns = 0
for _, b in ipairs(SuppressionRecruitmentFrame.quick.strip.buttons) do if b:IsShown() then shownBtns = shownBtns + 1 end end
eq("UIQuick displays all default quick message buttons", shownBtns, #NS.QuickShown())

-- Issue #8: GuildSync detects WoW Forever space-named characters joining guild
Reset()
NS.EnsureContact("Fo Oz", { level = 60, class = "Druid" })
local fooz = NS.FindContact("Fo Oz")
local matched = NS.OnGuildSystemMessage("Fo Oz has joined the guild.")
eq("OnGuildSystemMessage matches space-named player", matched, true)
eq("space-named player marked Recruited on guild join", fooz.status, NS.STATUS.RECRUITED)
-- Non-matching system message stays false
eq("unrelated system message ignored", NS.OnGuildSystemMessage("You have joined the guild chat channel."), false)

-- Issue #3: WhoResults keeps entries with hidden optional raceStr/classID, counts hidden entries, and reports hidden counts
Reset()
EnableSecrets()
whoRows = {
  { fullName = "HiddenRace", level = 60, classStr = "Druid", classFile = "DRUID", area = "Ironforge", raceStr = HIDDEN },
  { fullName = HIDDEN,       level = 60, classStr = "Druid", classFile = "DRUID", area = "Ironforge" },
}
C_FriendList.GetNumWhoResults = function() return #whoRows, #whoRows end
C_FriendList.GetWhoInfo = function(i) return whoRows[i] end
local added, total, _, skipped, skipCounts = NS.Harvest()
eq("WhoResults keeps player when only optional raceStr is hidden", NS.FindContact("HiddenRace") ~= nil, true)
eq("WhoResults counts entry with hidden required field in skipped", skipped, 1)
eq("WhoResults tracks skipCounts.hidden", skipCounts and skipCounts.hidden, 1)
C_FriendList.GetNumWhoResults = function() return HIDDEN, HIDDEN end
PRINTS = {}
NS.scan.busy = true
NS.scan.slice, NS.scan.city, NS.scan.plan = 1, "Ironforge", NS.PlanKey()
NS.OnWhoListUpdate()
has("WhoResults explains when client hides /who counts", PRINTS[#PRINTS] or "", "hidden")
DisableSecrets()

-- Issue #4: SettingsCloseout Escape cancels instead of saving; SettingsScan rejects inf/nan
Reset()
BuildPage("closeout")
local origThresh = SuppressionRecruitmentDB.settings.postTradeBigThreshold
local origHide = SuppressionRecruitmentDB.settings.postTradeAutoHideSec
local shortBoxes = {}
for _, fr in ipairs(FRAMES) do
  if fr.scripts and fr.scripts.OnEscapePressed and fr.GetWidth and (fr:GetWidth() == 64 or fr:GetWidth() == 54) then
    shortBoxes[fr:GetWidth()] = fr
  end
end
shortBoxes[64]:SetText("999")
shortBoxes[64].scripts.OnEscapePressed(shortBoxes[64])
shortBoxes[54]:SetText("77")
shortBoxes[54].scripts.OnEscapePressed(shortBoxes[54])
eq("SettingsCloseout Escape cancels threshold edit", SuppressionRecruitmentDB.settings.postTradeBigThreshold, origThresh)
eq("SettingsCloseout Escape cancels auto-hide edit", SuppressionRecruitmentDB.settings.postTradeAutoHideSec, origHide)
eq("SettingsCloseout Escape restores threshold box text", shortBoxes[64]:GetText(), tostring(math.floor(origThresh / 100)))
eq("SettingsCloseout Escape restores auto-hide box text", shortBoxes[54]:GetText(), tostring(origHide))

Reset()
BuildPage("scan")
local bandBox = NS.Settings.pages.scan.fields.bandSize
local origBand = SuppressionRecruitmentDB.settings.bandSize
bandBox:SetText("1e999")
local okInf = pcall(bandBox.scripts.OnEnterPressed, bandBox)
check("SettingsScan rejects 1e999 without error", okInf and SuppressionRecruitmentDB.settings.bandSize == origBand)
bandBox:SetText("nan")
local okNan = pcall(bandBox.scripts.OnEnterPressed, bandBox)
check("SettingsScan rejects nan without error", okNan and SuppressionRecruitmentDB.settings.bandSize == origBand)

-- Issue #9: UTF-8 safe truncation in UIList guild column and GuildSync Clean
Reset()
local utfGuild = "ABCDEFGHIJK\195\171Z" -- byte 12 is 0xC3 (lead byte of e-diaeresis)
local c7 = NS.EnsureContact("UtfTest", { level = 60, guild = utfGuild })
SuppressionRecruitmentFrame:Show()
NS.RefreshUINow()
local rowGuildText
for _, r in ipairs(SuppressionRecruitmentFrame.list.rows) do
  if r.entry and r.entry.key == c7.key then rowGuildText = r.guild:GetText() end
end
local lastByteBeforeDot = rowGuildText and rowGuildText:sub(-2, -2):byte() or 0
check("UIList truncates UTF-8 guild cleanly without dangling lead byte", lastByteBeforeDot ~= 0xC3 and rowGuildText == "ABCDEFGHIJK.")
local enc = NS.EncodeTeamEvent("invited", 1700000000, "ABCDEFGHIJK" .. string.rep("x", 36) .. "\195\171", 60, "DRUID", "TestGuild")
check("GuildSync EncodeTeamEvent never leaves trailing UTF-8 lead byte", enc ~= nil and not enc:find("\195|"))

-- Issue #5: Comms invite/guild-invite/add-friend pcall guard & no false success on error
Reset()
IsInGuild = function() return true end
CanGuildInvite = function() return true end
C_GuildInfo = { Invite = function() error("protected/failed") end }
C_PartyInfo = { InviteUnit = function() error("party failed") end }
C_FriendList.AddFriend = function() error("friend failed") end
local c8 = NS.EnsureContact("InvFail", { level = 60 })
local okG, resG = pcall(NS.GuildInviteContact, c8)
check("GuildInviteContact catches error and returns false", okG and resG == false)
eq("GuildInviteContact does not log history on error", #(c8.history or {}), 0)
local okP, resP = pcall(NS.InviteContact, c8)
check("InviteContact catches error and returns false", okP and resP == false)
local okF, resF = pcall(NS.AddFriendContact, c8)
check("AddFriendContact catches error and returns false", okF and resF == false)

-- Issue #6: Mail ScanInbox guards wasReturned with ns.Readable
Reset()
EnableSecrets()
local c9 = NS.EnsureContact("MailSec", { level = 60 })
c9.mailedAt = time()
GetInboxNumItems = function() return 1 end
GetInboxHeaderInfo = function() return nil, nil, "MailSec", "Hi", 5000, nil, 29, nil, nil, HIDDEN end
NS.ScanInbox()
DisableSecrets()
eq("Mail ScanInbox ignores mail with hidden wasReturned (no returned-mail history)", #(c9.history or {}), 0)
-- Readable wasReturned = false still funds the contact
GetInboxHeaderInfo = function() return nil, nil, "MailSec", "Hi", 5000, nil, 29, nil, nil, false end
NS.ScanInbox()
eq("Mail ScanInbox credits readable gift mail (wasReturned=false)", c9.status, NS.STATUS.FUNDED)
-- Readable wasReturned = nil also still funds a second contact
local c9b = NS.EnsureContact("MailNil", { level = 60 })
GetInboxHeaderInfo = function() return nil, nil, "MailNil", "Hi2", 5000, nil, 29, nil, nil, nil end
NS.ScanInbox()
eq("Mail ScanInbox credits readable gift mail (wasReturned=nil)", c9b.status, NS.STATUS.FUNDED)

-- TrimToBytes boundary checks (<= 0, UTF-8 lead byte)
eq("TrimToBytes maxLen=0 returns empty", NS.TrimToBytes("abc", 0), "")
eq("TrimToBytes maxLen=-2 returns empty", NS.TrimToBytes("abc", -2), "")
eq("TrimToBytes drops dangling UTF-8 lead byte", NS.TrimToBytes("ab\195\171", 3), "ab")

-- SettingsCloseout finite-but-huge overflow guard (1e308 * 100 -> inf)
Reset()
BuildPage("closeout")
local threshBefore = SuppressionRecruitmentDB.settings.postTradeBigThreshold
local tBox
for _, fr in ipairs(FRAMES) do
  if fr.scripts and fr.scripts.OnEscapePressed and fr.GetWidth and fr:GetWidth() == 64 then tBox = fr end
end
tBox:SetText("1e308")
tBox.scripts.OnEnterPressed(tBox)
eq("SettingsCloseout rejects 1e308*100 overflow", SuppressionRecruitmentDB.settings.postTradeBigThreshold, threshBefore)
