local ADDON_NAME, NS = ...

local SS = {}
NS.SS = SS
_G.RXPSmartSkip = SS

SS.ADDON_NAME = ADDON_NAME
SS.VERSION = "1.0.6"
SS.PREFIX = "RXPSS1"

-- Whether to keep quests that lead to a dungeon quest.
-- AUTO keeps them on a dungeon guide, except while Express Mode is active.
SS.DUNGEON_CHAINS = { AUTO = "auto", ON = "on", OFF = "off" }

local DEFAULTS = {
  enabled = true,
  autoSkip = false,          -- Safe Advisor by default; 1-click toggle for Auto-Skip
  aheadThreshold = 0.75,     -- Levels ahead (including rested projection) before suggesting skips
  outleveledThreshold = 2.0, -- Levels ahead (or above guide end level) to trigger Outleveled / Next-Guide check
  expressMode = false,       -- When outleveled, skip ALL local-only quests and keep only next-guide bridge/FP steps
  restedWeight = 0.55,       -- 100% rested bar ~= +0.55 extra level from passive mob kills
  minDetourYards = 240,      -- Minimum detour distance from mandatory route to flag as off-route
  freeRadiusYards = 120,     -- Within this distance of a mandatory step = "basically free" -> keep!
  greenLevelDelta = 4,       -- Quest level <= playerLevel - 4 counts as green/low-XP
  almostDonePct = 0.70,      -- Keep active quests already >= 70% complete (or <= 2 remaining & >= 50%)
  highlightCards = true,     -- Tint RXP step cards when a quest is a skip candidate
  showCategoryLine = true,   -- Show active RXP guide category right on the bar (great solo!)
  protectDungeonChains = SS.DUNGEON_CHAINS.AUTO,
  docked = true,
  drawerOpen = false,
  partySync = true,          -- Sync skips & effective level with party/dualbox partner
  pos = { point = "TOP", relativePoint = "TOP", x = 0, y = -160 },
}

local rxpAddonCache = nil
local questieDBCache = nil
local questieChecked = false

function SS.Print(msg)
  DEFAULT_CHAT_FRAME:AddMessage("|cff38bdf8[RXP SmartSkip]|r " .. tostring(msg))
end

function SS.GetCharKey()
  local guid = (type(UnitGUID) == "function" and UnitGUID("player")) or ""
  if type(guid) == "string" and guid ~= "" then
    return guid
  end
  local name = SS.GetSelfFullName()
  if not name or name == "" then
    name = (type(UnitName) == "function" and UnitName("player")) or "Player"
  end
  local realm = (type(GetRealmName) == "function" and GetRealmName()) or ""
  return tostring(name) .. "-" .. tostring(realm)
end

function SS.GetSelfGUID()
  return (type(UnitGUID) == "function" and UnitGUID("player")) or ""
end

function SS.GetShortName(fullName)
  if type(fullName) ~= "string" then return "" end
  return (fullName:match("^([^%-]+)")) or fullName
end

function SS.GetSelfFullName()
  if type(UnitNameUnmodified) == "function" then
    local ok, n, s = pcall(UnitNameUnmodified, "player")
    if ok and n and n ~= "" then
      if s and s ~= "" then return n .. " " .. s end
      return n
    end
  end
  return SS.GetShortName((type(UnitName) == "function" and UnitName("player")) or "")
end

function SS.IsSelfSender(sender)
  local sShort = SS.GetShortName(sender):lower()
  if sShort == "" then return false end
  local selfFull = SS.GetSelfFullName():lower()
  if selfFull ~= "" and sShort == selfFull then return true end
  -- Only fall back to first-name match when character has no WoW Forever surname
  if not selfFull:find(" ", 1, true) then
    local selfShort = SS.GetShortName((type(UnitName) == "function" and UnitName("player")) or ""):lower()
    if selfShort ~= "" and sShort == selfShort then return true end
  end
  return false
end

function SS.EnsureDB()
  if type(RXPSmartSkipDB) ~= "table" then RXPSmartSkipDB = {} end
  if type(RXPSmartSkipDB.settings) ~= "table" then RXPSmartSkipDB.settings = {} end
  if type(RXPSmartSkipDB.chars) ~= "table" then RXPSmartSkipDB.chars = {} end

  local s = RXPSmartSkipDB.settings
  for k, v in pairs(DEFAULTS) do
    if s[k] == nil then
      if type(v) == "table" then
        local copy = {}
        for tk, tv in pairs(v) do copy[tk] = tv end
        s[k] = copy
      else
        s[k] = v
      end
    end
  end

  local ck = SS.GetCharKey()
  if type(RXPSmartSkipDB.chars[ck]) ~= "table" then
    RXPSmartSkipDB.chars[ck] = { skippedQuests = {}, keptQuests = {} }
  end
  local ch = RXPSmartSkipDB.chars[ck]
  local fullName = SS.GetSelfFullName()
  if fullName and fullName ~= "" then
    ch.charName = fullName
  end
  if type(ch.skippedQuests) ~= "table" then ch.skippedQuests = {} end
  if type(ch.keptQuests) ~= "table" then ch.keptQuests = {} end

  SS.db = s
  SS.charDB = ch
  return s, ch
end

-- API Compatibility (WoW Forever 16001 + Classic Era / TBC)
function SS.RegisterPrefix(prefix)
  if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
    return C_ChatInfo.RegisterAddonMessagePrefix(prefix)
  elseif RegisterAddonMessagePrefix then
    return RegisterAddonMessagePrefix(prefix)
  end
  return false
end

function SS.SendAddonMsg(prefix, msg, channel, target)
  if C_ChatInfo and C_ChatInfo.SendAddonMessage then
    return C_ChatInfo.SendAddonMessage(prefix, msg, channel, target)
  elseif SendAddonMessage then
    return SendAddonMessage(prefix, msg, channel, target)
  end
  return false
end

function SS.IsQuestCompleted(qid)
  if not qid or qid <= 0 then return false end
  if C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted then
    return C_QuestLog.IsQuestFlaggedCompleted(qid) and true or false
  elseif IsQuestFlaggedCompleted then
    return IsQuestFlaggedCompleted(qid) and true or false
  end
  return false
end

function SS.IsOnQuest(qid)
  if not qid or qid <= 0 then return false end
  if C_QuestLog and C_QuestLog.IsOnQuest then
    local ok, res = pcall(C_QuestLog.IsOnQuest, qid)
    if ok then return res == true end
  end
  if C_QuestLog and C_QuestLog.GetLogIndexForQuestID then
    local ok, idx = pcall(C_QuestLog.GetLogIndexForQuestID, qid)
    if ok and idx and idx > 0 then return true end
  end
  if GetNumQuestLogEntries and GetQuestLogTitle then
    local n = GetNumQuestLogEntries() or 0
    for i = 1, n do
      local _, _, _, isHeader, _, _, _, id = GetQuestLogTitle(i)
      if not isHeader and id == qid then return true end
    end
  end
  return false
end

function SS.IsQuestReadyToTurnIn(qid)
  if not qid or qid <= 0 then return false end
  if C_QuestLog and C_QuestLog.IsComplete then
    local ok, done = pcall(C_QuestLog.IsComplete, qid)
    if ok and done == true then return true end
  end
  if GetNumQuestLogEntries and GetQuestLogTitle then
    local n = GetNumQuestLogEntries() or 0
    for i = 1, n do
      local _, _, _, isHeader, _, isComplete, _, id = GetQuestLogTitle(i)
      if not isHeader and id == qid then
        return isComplete == 1 or isComplete == true
      end
    end
  end
  return false
end

function SS.GetQuestProgress(qid)
  if not qid or qid <= 0 then return nil end
  local fulfilled, required = 0, 0

  if C_QuestLog and type(C_QuestLog.GetQuestObjectives) == "function" then
    local ok, objs = pcall(C_QuestLog.GetQuestObjectives, qid)
    if ok and type(objs) == "table" and #objs > 0 then
      for _, o in ipairs(objs) do
        if type(o) == "table" then
          local f = tonumber(o.numFulfilled)
          local r = tonumber(o.numRequired)
          if f and r and r > 0 then
            fulfilled = fulfilled + math.min(f, r)
            required = required + r
          elseif o.finished == true then
            fulfilled = fulfilled + 1
            required = required + 1
          else
            required = required + 1
          end
        end
      end
    end
  end

  if required == 0 and type(GetQuestLogIndexByID) == "function" and type(GetNumQuestLeaderBoards) == "function" and type(GetQuestLogLeaderBoard) == "function" then
    local okIdx, logIdx = pcall(GetQuestLogIndexByID, qid)
    if okIdx and logIdx and logIdx > 0 then
      local nObj = GetNumQuestLeaderBoards(logIdx) or 0
      for i = 1, nObj do
        local text, _, finished = GetQuestLogLeaderBoard(i, logIdx)
        if type(text) == "string" then
          local f, r = text:match("(%d+)%s*/%s*(%d+)")
          f, r = tonumber(f), tonumber(r)
          if f and r and r > 0 then
            fulfilled = fulfilled + math.min(f, r)
            required = required + r
          elseif finished then
            fulfilled = fulfilled + 1
            required = required + 1
          else
            required = required + 1
          end
        end
      end
    end
  end

  if required <= 0 then return nil end
  local remaining = math.max(0, required - fulfilled)
  return {
    fulfilled = fulfilled,
    required = required,
    remaining = remaining,
    pct = fulfilled / required,
  }
end

function SS.GetRXPAddon()
  if rxpAddonCache then return rxpAddonCache end
  if _G.LibStub then
    local okAce, ace = pcall(_G.LibStub, "AceAddon-3.0", true)
    if okAce and ace and ace.GetAddon then
      local ok, a = pcall(ace.GetAddon, ace, "RXPGuides", true)
      if ok and a then
        rxpAddonCache = a
        return a
      end
    end
  end
  if type(_G.RXPGuides) == "table" and _G.RXPGuides.currentGuide then
    rxpAddonCache = _G.RXPGuides
    return rxpAddonCache
  end
  return nil
end

function SS.GetQuestieDB()
  if questieDBCache then return questieDBCache end
  if questieChecked then return nil end
  -- Standalone QuestieDB addon (contract 6); Quest.Get(qid, field) matches QueryQuestSingle
  local lib = GetLibQuestieDB(6, ADDON_NAME)
  if lib then
    questieDBCache = { QueryQuestSingle = lib.Quest.Get }
    return questieDBCache
  end
  questieChecked = true
  return nil
end

function SS.GetQuestTitle(qid, fallback)
  if not qid or qid <= 0 then return fallback or "Quest" end
  local qdb = SS.GetQuestieDB()
  if qdb then
    local ok, name = pcall(qdb.QueryQuestSingle, qid, "name")
    if ok and type(name) == "string" and name ~= "" then
      return name
    end
  end
  if C_QuestLog and C_QuestLog.GetTitleForQuestID then
    local ok, t = pcall(C_QuestLog.GetTitleForQuestID, qid)
    if ok and type(t) == "string" and t ~= "" then
      return t
    end
  end
  local rxp = SS.GetRXPAddon()
  if rxp and type(rxp.GetQuestName) == "function" then
    local ok, t = pcall(rxp.GetQuestName, qid)
    if ok and type(t) == "string" and t ~= "" then
      return t
    end
  end
  return fallback or ("Quest #" .. tostring(qid))
end

function SS.GetQuestLevel(qid)
  if not qid or qid <= 0 then return nil end
  local qdb = SS.GetQuestieDB()
  if qdb then
    local ok, lvl = pcall(qdb.QueryQuestSingle, qid, "questLevel")
    if ok and type(lvl) == "number" and lvl > 0 then
      return lvl
    end
  end
  return nil
end

function SS.GetQuestNextInChain(qid)
  if not qid or qid <= 0 then return nil end
  local qdb = SS.GetQuestieDB()
  if not qdb then return nil end
  if type(qdb.GetNextQuestInChain) == "function" then
    local ok, nxt = pcall(qdb.GetNextQuestInChain, qid)
    if ok and type(nxt) == "number" and nxt > 0 then return nxt end
  end
  local ok, nxt = pcall(qdb.QueryQuestSingle, qid, "nextQuestInChain")
  if ok and type(nxt) == "number" and nxt > 0 then return nxt end
  return nil
end

function SS.GetQuestPreQuestLists(qid)
  if not qid or qid <= 0 then return nil, nil end
  local qdb = SS.GetQuestieDB()
  if not qdb then return nil, nil end
  local singleList, groupList = nil, nil
  local ok1, single = pcall(qdb.QueryQuestSingle, qid, "preQuestSingle")
  if ok1 and type(single) == "table" and #single > 0 then
    singleList = {}
    for _, pid in ipairs(single) do
      if type(pid) == "number" and pid > 0 then
        table.insert(singleList, pid)
      end
    end
    if #singleList == 0 then singleList = nil end
  end
  local ok2, grp = pcall(qdb.QueryQuestSingle, qid, "preQuestGroup")
  if ok2 and type(grp) == "table" and #grp > 0 then
    groupList = {}
    for _, pid in ipairs(grp) do
      if type(pid) == "number" and pid > 0 then
        table.insert(groupList, pid)
      end
    end
    if #groupList == 0 then groupList = nil end
  end
  return singleList, groupList
end

function SS.GetQuestPreQuests(qid)
  local singleList, groupList = SS.GetQuestPreQuestLists(qid)
  if not singleList and not groupList then return nil end
  local out = {}
  if singleList then
    for _, pid in ipairs(singleList) do out[pid] = true end
  end
  if groupList then
    for _, pid in ipairs(groupList) do out[pid] = true end
  end
  if next(out) == nil then return nil end
  return out
end

-- Finds every dungeon quest, then walks back through its prerequisites.
-- QuestieDB's dungeon list also covers raids and battlegrounds.
local function FindQuestsLeadingToDungeons()
  local leadsToDungeon = {}
  local lib = GetLibQuestieDB(6, ADDON_NAME)
  if not lib then return leadsToDungeon end

  local dungeonZones = {}
  for zoneId, dungeon in pairs(lib.Support.Get("ZoneDB").private.dungeons) do
    dungeonZones[zoneId] = true
    for _, alternativeZoneId in ipairs(dungeon[2] or {}) do dungeonZones[alternativeZoneId] = true end
  end

  local function MarkWithPrerequisites(qid)
    if leadsToDungeon[qid] then return end
    leadsToDungeon[qid] = true
    for prerequisite in pairs(SS.GetQuestPreQuests(qid) or {}) do MarkWithPrerequisites(prerequisite) end
  end

  -- QuestieDB files some dungeon quests under the zone outside, so also check where their targets live
  local function IsDungeonQuest(qid)
    if dungeonZones[lib.Quest.Get(qid, "zoneOrSort")] then return true end
    local objectives = lib.Quest.Get(qid, "objectives") or {}
    for _, creature in ipairs(objectives[1] or {}) do
      if dungeonZones[lib.Npc.Get(creature[1], "zoneID")] then return true end
    end
    for _, object in ipairs(objectives[2] or {}) do
      if dungeonZones[lib.Object.Get(object[1], "zoneID")] then return true end
    end
    return false
  end

  for _, qid in ipairs(lib.Quest.GetAllIds()) do
    if IsDungeonQuest(qid) then MarkWithPrerequisites(qid) end
  end
  return leadsToDungeon
end

local questsLeadingToDungeons = nil -- built on first use, once per session

function SS.LeadsToDungeon(qid)
  questsLeadingToDungeons = questsLeadingToDungeons or FindQuestsLeadingToDungeons()
  return questsLeadingToDungeons[qid] == true
end

local AUTO, ON, OFF = SS.DUNGEON_CHAINS.AUTO, SS.DUNGEON_CHAINS.ON, SS.DUNGEON_CHAINS.OFF
local NEXT_DUNGEON_CHAINS_SETTING = { [AUTO] = ON, [ON] = OFF, [OFF] = AUTO }

function SS.CycleDungeonChainProtection()
  SS.db.protectDungeonChains = NEXT_DUNGEON_CHAINS_SETTING[SS.db.protectDungeonChains]
end
