-- Suppression Recruitment: guild/unguilded filter, skip-reason counts, stale guild clearing,
-- online-check guild/race updates, DB migration from BegDB, and API/slash aliases.

local function eq(name, got, want)
  check(name .. (got == want and "" or (" (got " .. tostring(got) .. ", want " .. tostring(want) .. ")")), got == want)
end
local function has(name, hay, needle)
  local s = tostring(hay or "")
  check(name .. (s:find(needle, 1, true) and "" or (" (missing '" .. needle .. "' in '" .. s .. "')")),
    s:find(needle, 1, true) ~= nil)
end

-- 1. BegDB -> SuppressionRecruitmentDB one-time migration (leaves BegDB intact)
local legacy = {
  version = 1,
  settings = { minLevel = 15, maxLevel = 45, onlyGuildless = false },
  contacts = {
    ["alice"] = { key = "alice", full = "Alice", name = "Alice", status = "queued", level = 20, guild = "OldGuild" },
  },
  order = { "alice" },
}
Reset(nil, legacy)
eq("migration copies contacts to SuppressionRecruitmentDB",
  SuppressionRecruitmentDB.contacts["alice"] and SuppressionRecruitmentDB.contacts["alice"].name, "Alice")
eq("migration sets migratedFromBegDB flag", SuppressionRecruitmentDB.migratedFromBegDB, true)
eq("migration preserves legacy settings", SuppressionRecruitmentDB.settings.minLevel, 15)
eq("migration leaves BegDB intact for rollback", BegDB and BegDB.contacts["alice"] and BegDB.contacts["alice"].guild, "OldGuild")
eq("BegBuddyAPI aliases SuppressionRecruitmentAPI", BegBuddyAPI, SuppressionRecruitmentAPI)

-- Slash command aliases registered
local slashes = {}
for i = 1, 6 do
  local v = _G["SLASH_SUPPRESSIONRECRUITMENT" .. i]
  if v then slashes[v] = true end
end
eq("slash /sr registered", slashes["/sr"], true)
eq("slash /suppressionrecruitment registered", slashes["/suppressionrecruitment"], true)
eq("slash /beg alias registered", slashes["/beg"], true)
eq("slash /begbuddy alias registered", slashes["/begbuddy"], true)

-- 2. onlyGuildless harvest skip + accurate ScanMessage skip counts
Reset()
local whoRows = {
  { fullName = "GuildedOne",  fullGuildName = "Knights", level = 40, raceStr = "Human", classStr = "Paladin", classFile = "PALADIN", area = "Stormwind City" },
  { fullName = "SoloOne",     fullGuildName = "",        level = 38, raceStr = "Dwarf", classStr = "Hunter",  classFile = "HUNTER",  area = "Ironforge" },
  { fullName = "SoloTwo",     fullGuildName = "",        level = 35, raceStr = "Gnome", classStr = "Mage",    classFile = "MAGE",    area = "Ironforge" },
  { fullName = "\208\152\208\178\208\176\208\189", fullGuildName = "", level = 30, raceStr = "Human", classStr = "Warrior", classFile = "WARRIOR", area = "Stormwind City" },
}
C_FriendList.GetNumWhoResults = function() return #whoRows, #whoRows end
C_FriendList.GetWhoInfo = function(i) return whoRows[i] end
SuppressionRecruitmentDB.settings.onlyGuildless = true
SuppressionRecruitmentDB.settings.skipNonLatin = true
SuppressionRecruitmentDB.settings.skipGuildless = false

PRINTS = {}
NS.scan.busy = true
NS.scan.slice, NS.scan.city, NS.scan.plan = 1, "Stormwind City", NS.PlanKey()
NS.OnWhoListUpdate()
eq("onlyGuildless skips GuildedOne", NS.FindContact("GuildedOne"), nil)
eq("onlyGuildless keeps SoloOne", NS.FindContact("SoloOne") ~= nil, true)
eq("onlyGuildless keeps SoloTwo", NS.FindContact("SoloTwo") ~= nil, true)
local lastPrint = PRINTS[#PRINTS] or ""
has("ScanMessage reports guilded skip count accurately", lastPrint, "1 guilded")
has("ScanMessage reports non-Latin skip count accurately", lastPrint, "1 non-Latin")

-- 3. Stale c.guild clears when re-scanned guildless; partial updates preserve c.guild
local c = NS.EnsureContact("Quitter", { level = 45, class = "Rogue", guild = "Former Guild", race = "Human" })
eq("Quitter starts with guild", c.guild, "Former Guild")
NS.EnsureContact("Quitter", { level = 46 })
eq("partial update without guild preserves existing guild", c.guild, "Former Guild")
whoRows = {
  { fullName = "Quitter", fullGuildName = "", level = 47, raceStr = "Human", classStr = "Rogue", classFile = "ROGUE", area = "Stormwind City" },
}
NS.Harvest()
eq("re-scan as guildless clears stale c.guild", c.guild, nil)
eq("re-scan updates level", c.level, 47)

-- 4. Online check (FinishCheck) updates/clears guild and race
local chk = NS.EnsureContact("Mover", { level = 30, class = "Priest", guild = "OldGuild" })
whoRows = {
  { fullName = "Mover", fullGuildName = "NewGuild", level = 31, raceStr = "Night Elf", classStr = "Priest", classFile = "PRIEST", area = "Darnassus" },
}
NS.CheckContact(chk)
NS.OnWhoListUpdate()
eq("FinishCheck updates guild", chk.guild, "NewGuild")
eq("FinishCheck updates race", chk.race, "Night Elf")
whoRows = {
  { fullName = "Mover", fullGuildName = "", level = 32, raceStr = "Night Elf", classStr = "Priest", classFile = "PRIEST", area = "Darnassus" },
}
NS.CheckContact(chk)
NS.OnWhoListUpdate()
eq("FinishCheck clears guild when guildless", chk.guild, nil)

-- 5. FilteredList guildFilter: all / guildless / guilded (+ legacy hasGuild)
Reset()
NS.EnsureContact("HasGuild", { level = 50, guild = "Iron Raiders" })
NS.EnsureContact("NoGuild",  { level = 40 })
local fAll  = NS.FilteredList("queued", "", { guildFilter = "all" })
local fNone = NS.FilteredList("queued", "", { guildFilter = "guildless" })
local fIn   = NS.FilteredList("queued", "", { guildFilter = "guilded" })
local fLeg  = NS.FilteredList("queued", "", { hasGuild = true })
eq("guildFilter=all returns both", #fAll, 2)
eq("guildFilter=guildless returns only NoGuild", #fNone == 1 and fNone[1].name, "NoGuild")
eq("guildFilter=guilded returns only HasGuild", #fIn == 1 and fIn[1].name, "HasGuild")
eq("legacy hasGuild=true acts as guilded", #fLeg == 1 and fLeg[1].name, "HasGuild")

-- 6. SettingsScan exposes onlyGuildless switch & UI 3-state button cycles
NS.UI.Open()
local f = NS.UI.frame
eq("UI guildFilter starts at all", f.listFilters.guildFilter, "all")
f.hasGuildBtn.scripts.OnClick(f.hasGuildBtn)
eq("UI guildFilter click 1 -> guildless", f.listFilters.guildFilter, "guildless")
f.hasGuildBtn.scripts.OnClick(f.hasGuildBtn)
eq("UI guildFilter click 2 -> guilded", f.listFilters.guildFilter, "guilded")
f.hasGuildBtn.scripts.OnClick(f.hasGuildBtn)
eq("UI guildFilter click 3 -> all", f.listFilters.guildFilter, "all")

eq("SettingsScan has onlyGuildless default false", SuppressionRecruitmentDB.settings.onlyGuildless, false)

-- 7. Sortable Guild column (ascending: unguilded last; descending: unguilded first)
Reset()
local g1 = NS.EnsureContact("Beta",  { level = 40, guild = "Zeta Guild" })
local g2 = NS.EnsureContact("Alpha", { level = 30, guild = "Alpha Guild" })
local g3 = NS.EnsureContact("Solo",  { level = 50 })
SuppressionRecruitmentDB.settings.listSort = "guild"
SuppressionRecruitmentDB.settings.listSortDesc = false
local sAsc = NS.SortedList("queued")
eq("guild sort asc [1] Alpha Guild", sAsc[1].name, "Alpha")
eq("guild sort asc [2] Zeta Guild",  sAsc[2].name, "Beta")
eq("guild sort asc [3] unguilded last", sAsc[3].name, "Solo")
SuppressionRecruitmentDB.settings.listSortDesc = true
local sDesc = NS.SortedList("queued")
eq("guild sort desc [1] unguilded first", sDesc[1].name, "Solo")
eq("guild sort desc [2] Zeta Guild", sDesc[2].name, "Beta")
eq("guild sort desc [3] Alpha Guild", sDesc[3].name, "Alpha")
-- UIList Guild header exists
NS.UI.Open()
local hasGuildHead = false
for _, b in ipairs(NS.UI.frame.list.head or {}) do
  if b.key == "guild" then hasGuildHead = true end
end
eq("UIList has clickable Guild column header", hasGuildHead, true)

-- 8. Auto-filter archive checkbox & terminal-state safety
Reset()
local termDeclined = NS.EnsureContact("StayDeclined", { level = 40, guild = "Old" })
NS.SetStatus(termDeclined, NS.STATUS.DECLINED)
local wasQueued = NS.EnsureContact("WasQueued", { level = 35 })
SuppressionRecruitmentDB.settings.autoArchiveGuilded = true
whoRows = {
  { fullName = "BrandNewGuilded", fullGuildName = "Raiders", level = 60, raceStr = "Human", classStr = "Mage", classFile = "MAGE", area = "Stormwind City" },
  { fullName = "StayDeclined",    fullGuildName = "Raiders", level = 40, raceStr = "Human", classStr = "Mage", classFile = "MAGE", area = "Stormwind City" },
  { fullName = "WasQueued",       fullGuildName = "Raiders", level = 35, raceStr = "Human", classStr = "Mage", classFile = "MAGE", area = "Stormwind City" },
  { fullName = "BrandNewSolo",    fullGuildName = "",        level = 25, raceStr = "Dwarf", classStr = "Priest", classFile = "PRIEST", area = "Ironforge" },
}
C_FriendList.GetNumWhoResults = function() return #whoRows, #whoRows end
C_FriendList.GetWhoInfo = function(i) return whoRows[i] end
PRINTS = {}
NS.scan.busy = true
NS.scan.slice, NS.scan.city, NS.scan.plan = 1, "Stormwind City", NS.PlanKey()
NS.OnWhoListUpdate()
local bng = NS.FindContact("BrandNewGuilded")
local bns = NS.FindContact("BrandNewSolo")
eq("autoArchiveGuilded archives new guilded player", bng and bng.status, NS.STATUS.ARCHIVED)
eq("autoArchiveGuilded archives previously queued guilded player", wasQueued.status, NS.STATUS.ARCHIVED)
eq("autoArchiveGuilded never overwrites declined", termDeclined.status, NS.STATUS.DECLINED)
eq("autoArchiveGuilded leaves solo player queued", bns and bns.status, NS.STATUS.QUEUED)
has("ScanMessage reports auto-archived count", PRINTS[#PRINTS] or "", "Auto-archived 2 guilded")

-- 9. Recruitment template vars: {guild_desc}, {raid_days}, {role_needed}
GetGuildInfo = function() return "Suppression" end
SuppressionRecruitmentDB.settings.guildDesc = "chill raiding"
SuppressionRecruitmentDB.settings.raidDays = "Wed/Sun 7pm"
SuppressionRecruitmentDB.settings.roleNeeded = "healers & locks"
local sample = { name = "Vael", level = 60, class = "Priest" }
local recMsg = NS.RenderTemplate(sample, "{name}: {myguild} ({guild_desc}) needs {role_needed} on {raid_days}.")
eq("recruitment template renders custom vars", recMsg, "Vael: Suppression (chill raiding) needs healers & locks on Wed/Sun 7pm.")
eq("default template is recruitment-flavored", (NS.DEFAULT_TEMPLATE:find("{myguild}", 1, true) ~= nil), true)

-- 10. FUNDED = JOINED = RECRUITED aliases & Guild Invite gating/logging
eq("STATUS.RECRUITED aliases funded", NS.STATUS.RECRUITED, "funded")
eq("STATUS.JOINED aliases funded", NS.STATUS.JOINED, "funded")
local tabLabel
for _, t in ipairs(NS.TABS) do if t.id == "funded" then tabLabel = t.label end end
eq("funded tab displays as Recruited", tabLabel, "Recruited")

local invitedTarget = nil
local oldIsInGuild, oldCanGuildInvite, oldC_GuildInfo = IsInGuild, CanGuildInvite, C_GuildInfo
IsInGuild = function() return true end
CanGuildInvite = function() return false end
C_GuildInfo = { Invite = function(n) invitedTarget = n end }
local canG, whyG = NS.CanGuildInviteNow()
eq("GuildInvite blocked without permission", canG, false)
eq("GuildInvite returns false when disallowed", NS.GuildInviteContact(sample), false)
CanGuildInvite = function() return true end
local gTarget = NS.EnsureContact("RecruitMe", { level = 55, classToken = "MAGE", guild = "" })
eq("GuildInvite succeeds with permission", NS.GuildInviteContact(gTarget), true)
eq("GuildInvite called API with RecruitMe", invitedTarget, "RecruitMe")
IsInGuild, CanGuildInvite, C_GuildInfo = oldIsInGuild, oldCanGuildInvite, oldC_GuildInfo

-- 11. GuildSync: encode/decode/sanitize/255-byte cap/dedupe/GUILD-only/system join/Team tab
local sentAddon = {}
local oldChatInfo = C_ChatInfo
C_ChatInfo = {
  RegisterAddonMessagePrefix = function() end,
  SendAddonMessage = function(p, m, ch) sentAddon[#sentAddon + 1] = { p = p, m = m, ch = ch }; return true end,
}
local longGuild = string.rep("G", 300)
local enc = NS.EncodeTeamEvent("invited", 1700000000, "Bob|Evil", 60, "WARRIOR", longGuild)
eq("encoded payload <= 255 bytes", #enc <= 255, true)
eq("encoded payload strips pipes from target", enc:find("BobEvil", 1, true) ~= nil, true)
local dec = NS.DecodeTeamEvent(enc, "OfficerOne-Realm")
eq("decoded payload actor short name", dec and dec.actor, "OfficerOne")
eq("decoded payload action", dec and dec.action, "invited")
eq("decoded payload level", dec and dec.level, 60)
eq("decode rejects invalid action", NS.DecodeTeamEvent("v1|hack|1700000000|Bob|60|MAGE|", "Off"), nil)
eq("decode rejects newline injection", NS.DecodeTeamEvent("v1|invited|1700000000|Bob\nX|60|MAGE|", "Off"), nil)

local beforeLog = #NS.TeamLog()
eq("OnGuildAddonMessage ignores PARTY channel", NS.OnGuildAddonMessage("SUPRECRUIT", "v1|invited|1700000001|Alice|40|MAGE|", "PARTY", "OfficerTwo"), false)
eq("OnGuildAddonMessage accepts GUILD channel", NS.OnGuildAddonMessage("SUPRECRUIT", "v1|invited|1700000001|Alice|40|MAGE|", "GUILD", "OfficerTwo"), true)
eq("OnGuildAddonMessage dedupes identical entry", #NS.TeamLog() == beforeLog + 1, true)
NS.OnGuildAddonMessage("SUPRECRUIT", "v1|invited|1700000001|Alice|40|MAGE|", "GUILD", "OfficerTwo")
eq("duplicate entry not added twice", #NS.TeamLog() == beforeLog + 1, true)

-- System guild-join auto-promotes contacted -> RECRUITED
local joiner = NS.EnsureContact("NewMember", { level = 22, classToken = "DRUID" })
NS.SetStatus(joiner, NS.STATUS.CONTACTED)
eq("OnGuildSystemMessage detects guild join", NS.OnGuildSystemMessage("NewMember has joined the guild."), true)
eq("guild join promotes contacted -> RECRUITED", joiner.status, NS.STATUS.RECRUITED)

-- Team tab toggles pane cleanly
NS.UI.Open()
local f = NS.UI.frame
f.activeTab = "team"
NS.RefreshUINow()
eq("Team tab shows teamPane", f.teamPane:IsShown(), true)
eq("Team tab hides list", f.list:IsShown(), false)
C_ChatInfo = oldChatInfo

