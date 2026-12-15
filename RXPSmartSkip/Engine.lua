local _, NS = ...
local SS = NS.SS

local Engine = {}
SS.Engine = Engine

local PEER_TIMEOUT = 45.0
local MAX_CONSECUTIVE_SKIP = 12
local DEBOUNCE_SECONDS = 0.35

local lastSnap = nil
local peerCurve = nil
local lastPeerAt = 0
local hookedRXP = false
local hookedV1 = false
local hookedV2Active = false
local hookedV2List = false
local origSetStep = nil
local isAdvancing = false
local refreshToken = 0
local pendingAutoAdvance = false
local lastObservedGuide = ""
local lastObservedStep = 0
local lastBroadcastAt = 0
local loginAt = GetTime()

local function SanitizeField(s)
  if type(s) ~= "string" then return "" end
  return s:gsub("[|\r\n]", " ")
end

local function IsInPartyNotRaid()
  if type(IsInGroup) == "function" then
    return IsInGroup() and not (type(IsInRaid) == "function" and IsInRaid())
  end
  if type(GetNumPartyMembers) == "function" then
    return (GetNumPartyMembers() or 0) > 0
  end
  return false
end

function Engine.GetPeerCurve()
  if not peerCurve or (GetTime() - lastPeerAt > PEER_TIMEOUT) or not IsInPartyNotRaid() then
    return nil
  end
  return peerCurve
end

function Engine.GetLastSnapshot()
  return lastSnap
end

local function BroadcastParty(msg)
  local db = SS.EnsureDB()
  if not db.partySync or not IsInPartyNotRaid() then return end
  pcall(SS.SendAddonMsg, SS.PREFIX, msg, "PARTY")
end

function Engine.BroadcastState(force)
  local db = SS.EnsureDB()
  if not db.partySync or not IsInPartyNotRaid() then return end
  local now = GetTime()
  if not force and (now - lastBroadcastAt) < 4.0 then return end
  if not lastSnap then return end
  lastBroadcastAt = now
  local payload = string.format("STATE|%s|%s|%.3f|%s",
    SanitizeField(SS.GetSelfGUID()),
    SanitizeField(SS.GetSelfFullName()),
    tonumber(lastSnap.aheadProjected) or 0,
    SanitizeField(lastSnap.guideName or ""))
  BroadcastParty(payload)
end

local function IsDeadEmptyPlaceholder(snap, stepIdx)
  if not snap or not snap.stepMeta then return false end
  local sm = snap.stepMeta[stepIdx]
  if not sm or not sm.isEmptyPlaceholder or sm.hasEssential or sm.gotoPoint or #sm.qids > 0 then
    return false
  end
  if sm.requires then
    local rxp = SS.GetRXPAddon()
    local guide = rxp and rxp.currentGuide
    if guide and type(guide.labels) == "table" and type(guide.steps) == "table" then
      for reqName in string.gmatch(sm.requires, "%s*([^;]+)%s*") do
        local reqIdx = guide.labels[reqName]
        local reqStep = reqIdx and guide.steps[reqIdx]
        if reqStep and reqStep.sticky and reqStep.active and not (RXPCData and RXPCData.stepSkip and RXPCData.stepSkip[reqIdx]) then
          return false
        end
      end
    end
  end
  return true
end

-- Strict purity check: ONLY skip a step if EVERY quest on it is skipped (or auto-skippable)
-- and it contains ZERO travel/utility/essential elements!
local function IsStepExclusivelySkipped(snap, stepIdx, allowAutoMark)
  if not snap or not snap.stepMeta then return false, nil end
  if IsDeadEmptyPlaceholder(snap, stepIdx) then
    return true, nil
  end
  local sm = snap.stepMeta[stepIdx]
  if not sm or sm.hasEssential or #sm.qids == 0 then
    return false, nil
  end
  local db, charDB = SS.EnsureDB()

  -- Auto-skip pure orphan/missing-quest steps when Auto-Skip is ON (after login settle window)
  local orphan = snap.orphanSteps and snap.orphanSteps[stepIdx] or nil
  if allowAutoMark and db.autoSkip and orphan and (GetTime() - loginAt > 3.0) then
    return true, { {
      qid = orphan.primaryQid,
      name = orphan.name,
      reasonText = "not in quest log",
      chainIds = orphan.chainIds,
      localOnly = true,
    } }
  end

  local newlyMarked = {}
  for _, qid in ipairs(sm.qids) do
    if SS.IsQuestReadyToTurnIn(qid) then
      -- Never skip a step for a quest the player has already finished and can turn in!
      return false, nil
    elseif charDB.skippedQuests[qid] then
      -- already explicitly skipped
    elseif allowAutoMark and db.autoSkip and snap.isAhead and snap.candidateByQid[qid] and not SS.IsQuestReadyToTurnIn(qid) and not charDB.keptQuests[qid] then
      local cand = snap.candidateByQid[qid]
      -- Auto-skip unaccepted candidates OR #loop grind steps (even if already in quest log)
      if (not SS.IsOnQuest(qid)) or cand.isLoop then
        table.insert(newlyMarked, cand)
      else
        return false, nil
      end
    else
      return false, nil
    end
  end
  return true, newlyMarked
end

local function AdvancePastSkippedSteps(snap)
  if isAdvancing or not snap then return false end
  local rxp = SS.GetRXPAddon()
  if not rxp or type(rxp.SetStep) ~= "function" then return false end

  local db, charDB = SS.EnsureDB()
  if not db.enabled then return false end

  local cur = snap.curStep or 1
  local total = snap.totalSteps or 0
  if total <= 1 or cur >= total then return false end

  local target = cur
  local jumped = 0
  local autoMarkedList = {}

  while target < total and jumped < MAX_CONSECUTIVE_SKIP do
    local okSkip, newlyMarked = IsStepExclusivelySkipped(snap, target, true)
    if not okSkip then break end
    if newlyMarked then
      for _, cand in ipairs(newlyMarked) do
        local idsToSkip = (type(cand.chainIds) == "table" and #cand.chainIds > 0) and cand.chainIds or { cand.qid }
        for _, sqid in ipairs(idsToSkip) do
          if not charDB.skippedQuests[sqid] then
            local qName = (sqid == cand.qid and cand.name) or SS.GetQuestTitle(sqid)
            charDB.skippedQuests[sqid] = {
              name = qName,
              guide = snap.guideName,
              reason = cand.reasonText,
              auto = true,
              at = time(),
            }
            if not cand.localOnly then
              BroadcastParty(string.format("SKIP|%s|%d|%s", SanitizeField(SS.GetSelfGUID()), sqid, SanitizeField(qName or "")))
            end
          end
        end
        table.insert(autoMarkedList, cand)
      end
    end
    target = target + 1
    jumped = jumped + 1
  end

  if target <= cur then
    return false
  end

  isAdvancing = true
  pcall(rxp.SetStep, target)
  isAdvancing = false

  for _, cand in ipairs(autoMarkedList) do
    SS.Print(string.format("Auto-skipped |cfffbbf24%s|r (%s).", cand.name or ("Quest #" .. cand.qid), cand.reasonText or "ahead of curve"))
  end
  return true
end

function Engine.SkipQuest(qid, name, reason, fromPeer)
  qid = tonumber(qid)
  if not qid or qid <= 0 then return end
  local _, charDB = SS.EnsureDB()
  charDB.keptQuests[qid] = nil
  charDB.skippedQuests[qid] = {
    name = name or SS.GetQuestTitle(qid),
    guide = lastSnap and lastSnap.guideName or "",
    reason = reason or "manual",
    at = time(),
  }
  if not fromPeer then
    SS.Print(string.format("Skipped |cfffbbf24%s|r — its steps in this guide will be skipped.", charDB.skippedQuests[qid].name))
    if SS.IsOnQuest(qid) then
      SS.Print(string.format("Tip: You already have |cfffbbf24%s|r in your quest log — abandon it if you don't plan to finish it.", charDB.skippedQuests[qid].name))
    end
    BroadcastParty(string.format("SKIP|%s|%d|%s", SanitizeField(SS.GetSelfGUID()), qid, SanitizeField(charDB.skippedQuests[qid].name or "")))
  end
  Engine.Refresh(true)
end

function Engine.SkipQuestChain(chainIds, primaryName, reason, localOnly)
  if type(chainIds) ~= "table" or #chainIds == 0 then return end
  local _, charDB = SS.EnsureDB()
  local count = 0
  local primaryId = tonumber(chainIds[1])
  for _, rawId in ipairs(chainIds) do
    local qid = tonumber(rawId)
    if qid and qid > 0 then
      local qName = (qid == primaryId and primaryName) or SS.GetQuestTitle(qid)
      charDB.keptQuests[qid] = nil
      charDB.skippedQuests[qid] = {
        name = qName,
        guide = lastSnap and lastSnap.guideName or "",
        reason = reason or "force-skipped chain",
        at = time(),
      }
      if not localOnly then
        BroadcastParty(string.format("SKIP|%s|%d|%s", SanitizeField(SS.GetSelfGUID()), qid, SanitizeField(qName or "")))
      end
      count = count + 1
    end
  end
  if count > 1 then
    SS.Print(string.format("Skipped |cfffbbf24%s|r + %d follow-up quest(s) in its chain%s.",
      primaryName or ("Quest #" .. tostring(primaryId)), count - 1, localOnly and " (this character only)" or ""))
  elseif count == 1 then
    SS.Print(string.format("Skipped |cfffbbf24%s|r%s.",
      primaryName or ("Quest #" .. tostring(primaryId)), localOnly and " (this character only)" or ""))
  end
  if primaryId and SS.IsOnQuest(primaryId) then
    SS.Print(string.format("Tip: Abandon |cfffbbf24%s|r in your quest log if you don't plan to finish it.", primaryName or ("Quest #" .. tostring(primaryId))))
  end
  Engine.Refresh(true)
end

function Engine.UnskipQuest(qid, fromPeer)
  qid = tonumber(qid)
  if not qid or qid <= 0 then return end
  local _, charDB = SS.EnsureDB()
  local old = charDB.skippedQuests[qid]
  charDB.skippedQuests[qid] = nil
  if not fromPeer then
    if old then
      SS.Print("Restored |cff4ade80" .. tostring(old.name or ("Quest #" .. qid)) .. "|r.")
    end
    BroadcastParty(string.format("UNSKIP|%s|%d", SanitizeField(SS.GetSelfGUID()), qid))
  end
  Engine.Refresh(false)
end

function Engine.KeepQuest(qid)
  qid = tonumber(qid)
  if not qid or qid <= 0 then return end
  local _, charDB = SS.EnsureDB()
  charDB.skippedQuests[qid] = nil
  charDB.keptQuests[qid] = true
  SS.Print("Marked |cff4ade80" .. SS.GetQuestTitle(qid) .. "|r as Keep (won't suggest skipping).")
  Engine.Refresh(false)
end

function Engine.ResetCharacterSkips()
  local _, charDB = SS.EnsureDB()
  charDB.skippedQuests = {}
  charDB.keptQuests = {}
  SS.Print("Cleared all skipped & kept quest overrides for this character.")
  Engine.Refresh(false)
end

function Engine.LoadNextGuide()
  local rxp = SS.GetRXPAddon()
  local snap = lastSnap or SS.Analyzer.Analyze(Engine.GetPeerCurve())
  if not rxp or not snap or not snap.nextGuideObj or type(rxp.LoadGuide) ~= "function" then
    SS.Print("No next guide found for the current guide.")
    return false
  end
  local targetName = snap.nextGuideName or "next guide"
  local ok = pcall(rxp.LoadGuide, rxp, snap.nextGuideObj)
  if ok then
    SS.Print("Loaded next guide: |cff38bdf8" .. tostring(targetName) .. "|r.")
    Engine.ScheduleRefresh(0.35, false)
    return true
  end
  SS.Print("Could not load next guide: " .. tostring(targetName))
  return false
end

local function RestoreCompletedSkippedQuests()
  local _, charDB = SS.EnsureDB()
  if type(charDB.skippedQuests) ~= "table" then return end
  local restored = {}
  for qid, info in pairs(charDB.skippedQuests) do
    if SS.IsOnQuest(qid) and SS.IsQuestReadyToTurnIn(qid) then
      table.insert(restored, { qid = qid, name = (type(info) == "table" and info.name) or SS.GetQuestTitle(qid) })
    end
  end
  for _, item in ipairs(restored) do
    charDB.skippedQuests[item.qid] = nil
    SS.Print("Completed |cff4ade80" .. tostring(item.name) .. "|r — restored so RXP guides you to turn it in!")
  end
end

function Engine.Refresh(tryAutoAdvance)
  local db = SS.EnsureDB()
  if not db.enabled then
    pendingAutoAdvance = false
    if SS.UI and SS.UI.Update then SS.UI.Update(nil) end
    return
  end

  RestoreCompletedSkippedQuests()

  local shouldAdvance = (tryAutoAdvance == true) or pendingAutoAdvance
  pendingAutoAdvance = false

  lastSnap = SS.Analyzer.Analyze(Engine.GetPeerCurve())
  lastObservedGuide = lastSnap.guideName or ""
  lastObservedStep = lastSnap.curStep or 0

  if shouldAdvance and AdvancePastSkippedSteps(lastSnap) then
    -- Re-analyze after advancing step so UI immediately reflects the new step
    lastSnap = SS.Analyzer.Analyze(Engine.GetPeerCurve())
    lastObservedStep = lastSnap.curStep or 0
  end

  Engine.BroadcastState(false)
  if SS.UI and SS.UI.Update then
    SS.UI.Update(lastSnap)
  end
end

function Engine.ScheduleRefresh(delay, tryAutoAdvance)
  if tryAutoAdvance == true then
    pendingAutoAdvance = true
  end
  refreshToken = refreshToken + 1
  local tok = refreshToken
  local wait = tonumber(delay) or DEBOUNCE_SECONDS
  local function run()
    if tok ~= refreshToken then return end
    Engine.Refresh(pendingAutoAdvance)
  end
  if C_Timer and C_Timer.After then
    C_Timer.After(wait, run)
  else
    run()
  end
end

local cardTintPending = false
local cardPosPending = false

local function RunCardTint()
  cardTintPending = false
  local doPos = cardPosPending
  cardPosPending = false
  if not SS.UI then return end
  if doPos and SS.UI.ApplyPosition then
    SS.UI.ApplyPosition()
  end
  if SS.UI.ApplyCardHighlights then
    SS.UI.ApplyCardHighlights(lastSnap)
  end
end

local function ScheduleCardTint(includePosition)
  if not SS.UI then return end
  if includePosition ~= false then
    cardPosPending = true
  end
  if cardTintPending then return end
  cardTintPending = true
  if C_Timer and C_Timer.After then
    C_Timer.After(0.05, RunCardTint)
  else
    RunCardTint()
  end
end

local function HookRXP()
  local rxp = SS.GetRXPAddon()
  if not rxp then return end

  if not hookedRXP and type(rxp.SetStep) == "function" then
    hookedRXP = true
    origSetStep = rxp.SetStep
    rxp.SetStep = function(...)
      local ok, r1, r2 = pcall(origSetStep, ...)
      if not isAdvancing then
        Engine.ScheduleRefresh(0.18, true)
      end
      ScheduleCardTint(true)
      if ok then return r1, r2 end
    end
  end

  if not hookedV1 and rxp.RXPFrame then
    hookedV1 = true
    if type(rxp.UpdateTheme) == "function" then
      hooksecurefunc(rxp, "UpdateTheme", function() ScheduleCardTint(false) end)
    end
    if type(rxp.LoadGuide) == "function" then
      hooksecurefunc(rxp, "LoadGuide", function()
        Engine.ScheduleRefresh(0.25, false)
        ScheduleCardTint(true)
      end)
    end
    if type(rxp.RXPFrame.SetStepFrameAnchor) == "function" then
      hooksecurefunc(rxp.RXPFrame, "SetStepFrameAnchor", function() ScheduleCardTint(true) end)
    end
    if rxp.RXPFrame.BottomFrame and type(rxp.RXPFrame.BottomFrame.UpdateFrame) == "function" then
      hooksecurefunc(rxp.RXPFrame.BottomFrame, "UpdateFrame", function(self, stepn)
        if stepn ~= nil or (type(self) == "table" and self.step ~= nil) then
          return
        end
        ScheduleCardTint(false)
      end)
    end
    if rxp.RXPFrame.CurrentStepFrame and type(rxp.RXPFrame.CurrentStepFrame.UpdateText) == "function" then
      hooksecurefunc(rxp.RXPFrame.CurrentStepFrame, "UpdateText", function() ScheduleCardTint(false) end)
    end
  end

  if rxp.v2 and not hookedV2Active then
    hookedV2Active = true
    if type(rxp.v2.UpdateActiveStepsFrame) == "function" then
      hooksecurefunc(rxp.v2, "UpdateActiveStepsFrame", function() ScheduleCardTint(false) end)
    end
    if type(rxp.v2.UpdateActiveStepTheme) == "function" then
      hooksecurefunc(rxp.v2, "UpdateActiveStepTheme", function() ScheduleCardTint(false) end)
    end
  end

  if rxp.v2 and type(rxp.v2.IsEnabled) == "function" and rxp.v2:IsEnabled() and not hookedV2List then
    local gw = (rxp.v2.state and rxp.v2.state.guideWindow) or nil
    if gw and gw.guideSteps and type(gw.guideSteps.SetRows) == "function" then
      hookedV2List = true
      hooksecurefunc(gw.guideSteps, "SetRows", function() ScheduleCardTint(false) end)
    end
  end
end

local function HandleAddonMessage(prefix, msg, _, sender)
  if prefix ~= SS.PREFIX or type(msg) ~= "string" then return end
  if SS.IsSelfSender(sender) then return end
  local db = SS.EnsureDB()
  if not db.partySync then return end

  local cmd, pGuid, a, b, c = strsplit("|", msg)
  if pGuid and pGuid ~= "" and pGuid == SS.GetSelfGUID() then return end

  if cmd == "STATE" then
    local aheadNum = tonumber(b)
    if aheadNum then
      peerCurve = {
        guid = pGuid,
        name = (a and a ~= "") and a or SS.GetShortName(sender),
        aheadProjected = aheadNum,
        guideName = c or "",
      }
      lastPeerAt = GetTime()
      Engine.ScheduleRefresh(0.25, false)
    end
  elseif cmd == "SKIP" then
    local qid = tonumber(a)
    if qid and qid > 0 then
      Engine.SkipQuest(qid, (b and b ~= "") and b or nil, "synced from partner", true)
    end
  elseif cmd == "UNSKIP" then
    local qid = tonumber(a)
    if qid and qid > 0 then
      Engine.UnskipQuest(qid, true)
    end
  end
end

-- Event driver + lightweight guide-change watcher
local ev = CreateFrame("Frame")
local EVENTS = {
  "PLAYER_LOGIN",
  "PLAYER_ENTERING_WORLD",
  "PLAYER_XP_UPDATE",
  "PLAYER_LEVEL_UP",
  "UPDATE_EXHAUSTION",
  "QUEST_LOG_UPDATE",
  "QUEST_ACCEPTED",
  "QUEST_TURNED_IN",
  "GROUP_ROSTER_UPDATE",
  "CHAT_MSG_ADDON",
}
for _, e in ipairs(EVENTS) do
  pcall(ev.RegisterEvent, ev, e)
end

ev:SetScript("OnEvent", function(_, event, ...)
  if event == "PLAYER_LOGIN" then
    loginAt = GetTime()
    SS.EnsureDB()
    SS.RegisterPrefix(SS.PREFIX)
    HookRXP()
    if SS.UI and SS.UI.Create then SS.UI.Create() end
    Engine.ScheduleRefresh(1.0, false)
    if C_Timer and C_Timer.NewTicker then
      C_Timer.NewTicker(2.0, function()
        if not SS.db or not SS.db.enabled then return end
        HookRXP()
        local g = (RXPCData and RXPCData.currentGuideName) or ""
        local st = (RXPCData and tonumber(RXPCData.currentStep)) or 0
        if g ~= lastObservedGuide or st ~= lastObservedStep then
          Engine.Refresh(true)
        end
      end)
    end
    SS.Print("v" .. SS.VERSION .. " loaded. Click the bar under RestedXP or type /rxpskip.")
  elseif event == "PLAYER_ENTERING_WORLD" then
    HookRXP()
    Engine.ScheduleRefresh(0.8, false)
  elseif event == "CHAT_MSG_ADDON" then
    HandleAddonMessage(...)
  elseif event == "QUEST_ACCEPTED" then
    local a1, a2 = ...
    local qid = tonumber(a2) or tonumber(a1)
    if qid and qid > 0 then
      local _, charDB = SS.EnsureDB()
      if charDB.skippedQuests[qid] then
        local oldName = charDB.skippedQuests[qid].name
        charDB.skippedQuests[qid] = nil
        SS.Print("Accepted |cff4ade80" .. tostring(oldName or SS.GetQuestTitle(qid)) .. "|r — removed from skipped list.")
      end
    end
    Engine.ScheduleRefresh(DEBOUNCE_SECONDS, false)
  elseif event == "GROUP_ROSTER_UPDATE" then
    if not IsInPartyNotRaid() then
      peerCurve = nil
    else
      Engine.BroadcastState(true)
    end
    Engine.ScheduleRefresh(0.4, false)
  else
    Engine.ScheduleRefresh(DEBOUNCE_SECONDS, false)
  end
end)

-- Slash commands
SLASH_RXPSMARTSKIP1 = "/rxpskip"
SLASH_RXPSMARTSKIP2 = "/smartskip"
SlashCmdList["RXPSMARTSKIP"] = function(msg)
  local db = SS.EnsureDB()
  local cmd = string.lower(tostring(msg or "")):gsub("^%s+", ""):gsub("%s+$", "")
  if cmd == "on" or cmd == "enable" then
    db.enabled = true
    Engine.Refresh(false)
    SS.Print("Enabled.")
  elseif cmd == "off" or cmd == "disable" then
    db.enabled = false
    if SS.UI and SS.UI.Update then SS.UI.Update(nil) end
    SS.Print("Disabled.")
  elseif cmd == "auto" then
    db.autoSkip = not db.autoSkip
    SS.Print("Auto-Skip = " .. (db.autoSkip and "|cff4ade80ON|r" or "|cfffbbf24OFF (Advisor only)|r"))
    Engine.Refresh(db.autoSkip)
  elseif cmd == "express" or cmd == "fast" then
    db.expressMode = not db.expressMode
    SS.Print("Outleveled Express Mode = " .. (db.expressMode and "|cffc084fcON|r (keeps only next-guide bridge quests & FPs)" or "|cff94a3b8OFF|r"))
    Engine.Refresh(db.autoSkip)
  elseif cmd == "dungeons" then
    SS.CycleDungeonChainProtection()
    SS.Print("Protect chains leading to dungeon quests = " .. db.protectDungeonChains)
    Engine.Refresh(db.autoSkip)
  elseif cmd == "next" or cmd == "nextguide" then
    Engine.LoadNextGuide()
  elseif cmd == "dock" then
    db.docked = not db.docked
    SS.Print("HUD Docking = " .. (db.docked and "Docked to RestedXP" or "Free (drag to move)"))
    if SS.UI and SS.UI.Update then SS.UI.Update(lastSnap) end
  elseif cmd == "cat" or cmd == "category" then
    db.showCategoryLine = not db.showCategoryLine
    SS.Print("Guide Category strip = " .. (db.showCategoryLine and "Shown" or "Hidden"))
    if SS.UI and SS.UI.Update then SS.UI.Update(lastSnap) end
  elseif cmd == "cards" or cmd == "tint" or cmd == "highlight" then
    db.highlightCards = not db.highlightCards
    SS.Print("Step Card Highlighting = " .. (db.highlightCards and "|cff4ade80ON|r" or "|cfffbbf24OFF|r"))
    if SS.UI and SS.UI.ApplyCardHighlights then SS.UI.ApplyCardHighlights(lastSnap) end
  elseif cmd == "reset" then
    Engine.ResetCharacterSkips()
  elseif cmd == "status" then
    Engine.Refresh(false)
    if lastSnap then
      SS.Print(string.format("Guide: [%s] %s (Step %d/%d) | Ahead: %+.2f Lv (Rested %d%% -> %+.2f Lv) | %d skip candidate(s)",
        lastSnap.guideGroup or "?", lastSnap.guideName or "?", lastSnap.curStep or 0, lastSnap.totalSteps or 0,
        lastSnap.aheadNow or 0, lastSnap.restedPct or 0, lastSnap.effectiveAhead or 0, #(lastSnap.candidates or {})))
    end
  else
    db.drawerOpen = not db.drawerOpen
    Engine.Refresh(false)
  end
end
