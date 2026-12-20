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
