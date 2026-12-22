-- Suppression Recruitment / GuildSync.lua
-- Guildmate addon sync over addon messages (prefix "SUPRECRUIT", GUILD channel only).
-- Syncs recruitment actions (invited, recruited, whispered, joined) across officers,
-- capped at 200 newest entries and strictly under 255 bytes per payload.

local _, ns = ...

local PREFIX = "SUPRECRUIT"
local MAX_LOG = 200
local MAX_PAYLOAD = 255
local SYNC_COOLDOWN = 60
local SYNC_REPLY_CAP = 10

local ALLOWED_ACTIONS = {
  invited = true,
  recruited = true,
  whispered = true,
  joined = true,
}

ns.SYNC_PREFIX = PREFIX
ns.lastSyncPingAt = nil

local function Clean(s, maxLen)
  if type(s) ~= "string" then s = tostring(s or "") end
  s = s:gsub("[|%c]", ""):gsub("^%s+", ""):gsub("%s+$", "")
  if maxLen and #s > maxLen then s = ns.TrimToBytes(s, maxLen) end
  return s
end

local function EnsureLog()
  if type(SuppressionRecruitmentDB) ~= "table" then return {} end
  if type(SuppressionRecruitmentDB.teamLog) ~= "table" then SuppressionRecruitmentDB.teamLog = {} end
  return SuppressionRecruitmentDB.teamLog
end

local function DedupeKey(entry)
  return table.concat({
    tostring(entry.ts or 0),
    ns.StrLower(tostring(entry.actor or "")),
    ns.StrLower(tostring(entry.target or "")),
    tostring(entry.action or ""),
  }, ":")
end

local function AddEntry(entry)
  if not entry or not ALLOWED_ACTIONS[entry.action] then return false end
  if not entry.target or entry.target == "" then return false end
  local log = EnsureLog()
  local key = DedupeKey(entry)
  for i = 1, #log do
    if DedupeKey(log[i]) == key then return false end
  end
  log[#log + 1] = entry
  table.sort(log, function(a, b)
    local ta, tb = tonumber(a.ts) or 0, tonumber(b.ts) or 0
    if ta ~= tb then return ta > tb end
    return tostring(a.target or "") < tostring(b.target or "")
  end)
  while #log > MAX_LOG do table.remove(log) end
  return true
end

-- Encodes one team event into strictly <= 255 bytes:
-- v1|action|ts|target|level|classToken|guild
function ns.EncodeTeamEvent(action, ts, target, level, classToken, guild)
  if not ALLOWED_ACTIONS[action] then return nil end
  local tgt = Clean(target, 48)
  if tgt == "" then return nil end
  local lvl = tonumber(level) and tostring(math.floor(tonumber(level))) or ""
  local cls = Clean(classToken, 16)
  local gld = Clean(guild, 48)
  local t = tostring(math.floor(tonumber(ts) or time()))
  local msg = table.concat({ "v1", action, t, tgt, lvl, cls, gld }, "|")
  if #msg > MAX_PAYLOAD then
    local over = #msg - MAX_PAYLOAD
    if #gld > over then gld = ns.TrimToBytes(gld, #gld - over) else gld = "" end
    msg = table.concat({ "v1", action, t, tgt, lvl, cls, gld }, "|")
    if #msg > MAX_PAYLOAD then msg = ns.TrimToBytes(msg, MAX_PAYLOAD) end
  end
  return msg
end

-- Decodes and validates an incoming v1 payload. Returns entry table or nil.
function ns.DecodeTeamEvent(raw, actor)
  if type(raw) ~= "string" or #raw == 0 or #raw > MAX_PAYLOAD then return nil end
  if raw:find("[\r\n%z]") then return nil end
  local ver, action, ts, target, level, classToken, guild
  if type(strsplit) == "function" then
    ver, action, ts, target, level, classToken, guild = strsplit("|", raw)
  else
    local parts = {}
    for p in (raw .. "|"):gmatch("([^|]*)|") do parts[#parts + 1] = p end
    ver, action, ts, target, level, classToken, guild = parts[1], parts[2], parts[3], parts[4], parts[5], parts[6], parts[7]
  end
  if ver ~= "v1" then return nil end
  action = Clean(action, 16)
  if not ALLOWED_ACTIONS[action] then return nil end
  target = Clean(target, 48)
  if target == "" then return nil end
  local tnum = tonumber(ts)
  local now = (type(time) == "function" and time()) or 0
  if not tnum or tnum <= 0 or (now > 0 and tnum > now + 300) then return nil end
  return {
    action = action,
    ts = math.floor(tnum),
    actor = Clean(ns.ShortName(actor) or actor or "?", 32),
    target = target,
    level = tonumber(level) or nil,
    classToken = Clean(classToken, 16) ~= "" and Clean(classToken, 16) or nil,
    guild = Clean(guild, 48) ~= "" and Clean(guild, 48) or nil,
  }
end

local function SendAddon(msg)
  if type(msg) ~= "string" or msg == "" or #msg > MAX_PAYLOAD then return false end
  if type(IsInGuild) == "function" and not IsInGuild() then return false end
  local send = (C_ChatInfo and C_ChatInfo.SendAddonMessage) or _G.SendAddonMessage
  if type(send) ~= "function" then return false end
  local ok = pcall(send, PREFIX, msg, "GUILD")
  return ok
end

local function RegisterPrefix()
  local reg = (C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix) or _G.RegisterAddonMessagePrefix
  if type(reg) == "function" then pcall(reg, PREFIX) end
end

function ns.TeamLog()
  return EnsureLog()
end

-- Records a recruitment event locally and optionally broadcasts it to GUILD.
function ns.RecordTeamEvent(action, target, meta, broadcast)
  if not ALLOWED_ACTIONS[action] then return false end
  local tgt = Clean(ns.ShortName(target) or target, 48)
  if tgt == "" then return false end
  local actor = Clean(ns.selfName or (UnitName and UnitName("player")) or "Me", 32)
  local ts = time()
  local entry = {
    action = action,
    ts = ts,
    actor = actor,
    target = tgt,
    level = meta and tonumber(meta.level) or nil,
    classToken = meta and meta.classToken and Clean(meta.classToken, 16) or nil,
    guild = meta and meta.guild and Clean(meta.guild, 48) or nil,
  }
  if entry.classToken == "" then entry.classToken = nil end
  if entry.guild == "" then entry.guild = nil end
  local added = AddEntry(entry)
  if broadcast then
    local payload = ns.EncodeTeamEvent(action, ts, tgt, entry.level, entry.classToken, entry.guild)
    if payload then SendAddon(payload) end
  end
  if added and ns.RefreshUI then ns.RefreshUI() end
  return added
end

-- Throttled SYNC request (60s cooldown). Other officers reply with up to 10 recent entries.
function ns.SendTeamSync(force)
  local now = GetTime and GetTime() or time()
  if not force and ns.lastSyncPingAt and (now - ns.lastSyncPingAt) < SYNC_COOLDOWN then
    return false
  end
  if SendAddon("SYNC") then
    ns.lastSyncPingAt = now
    return true
  end
  return false
end

local lastSyncReplyAt = nil
local function ReplyWithRecent()
  local now = GetTime and GetTime() or time()
  if lastSyncReplyAt and (now - lastSyncReplyAt) < SYNC_COOLDOWN then return end
  lastSyncReplyAt = now
  local log = EnsureLog()
  local n = math.min(#log, SYNC_REPLY_CAP)
  for i = 1, n do
    local e = log[i]
    local payload = ns.EncodeTeamEvent(e.action, e.ts, e.target, e.level, e.classToken, e.guild)
    if payload then SendAddon(payload) end
  end
end

function ns.OnGuildAddonMessage(prefix, msg, channel, sender)
  if prefix ~= PREFIX then return false end
  if channel ~= "GUILD" then return false end
  if not ns.Readable(msg, sender) then return false end
  if type(msg) ~= "string" then return false end

  local me = ns.selfName and ns.StrLower(ns.selfName) or nil
  local who = ns.ShortName(sender) or sender
  if me and who and ns.StrLower(who) == me then return false end

  if msg == "SYNC" then
    ReplyWithRecent()
    return true
  end

  local entry = ns.DecodeTeamEvent(msg, sender)
  if not entry then return false end
  if AddEntry(entry) and ns.RefreshUI then ns.RefreshUI() end
  return true
end

-- Detects "<name> has joined the guild" in English clients without breaking non-English ones.
function ns.OnGuildSystemMessage(msg)
  if type(msg) ~= "string" or not ns.Readable(msg) then return false end
  local joined = msg:match("^([%w%-\192-\255][%w %-\192-\255]*) has joined the guild%.?$")
  if joined then joined = joined:gsub("%s+$", "") end
  if not joined or joined == "" then return false end
  local c = ns.FindContact and ns.FindContact(joined) or nil
  local meta = c and { level = c.level, classToken = c.classToken, guild = c.guild } or nil
  ns.RecordTeamEvent("joined", joined, meta, true)
  if c and not ns.TERMINAL[c.status] then
    ns.PushHistory(c, "sys", "Joined the guild")
    ns.SetStatus(c, ns.STATUS.RECRUITED, "joined guild")
  end
  return true
end

-- Lua 5.1/Fengari safe fallback for strsplit when running outside WoW
if not strsplit then
  function ns._SplitPipe(raw)
    local parts = {}
    for p in (raw .. "|"):gmatch("([^|]*)|") do parts[#parts + 1] = p end
    return unpack(parts)
  end
end

local syncFrame = CreateFrame("Frame")
syncFrame:RegisterEvent("PLAYER_LOGIN")
syncFrame:RegisterEvent("CHAT_MSG_ADDON")
syncFrame:RegisterEvent("CHAT_MSG_SYSTEM")
syncFrame:SetScript("OnEvent", function(_, event, a1, a2, a3, a4)
  if event == "PLAYER_LOGIN" then
    RegisterPrefix()
    ns.SendTeamSync(false)
  elseif event == "CHAT_MSG_ADDON" then
    ns.OnGuildAddonMessage(a1, a2, a3, a4)
  elseif event == "CHAT_MSG_SYSTEM" then
    ns.OnGuildSystemMessage(a1)
  end
end)
