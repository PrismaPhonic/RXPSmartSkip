local _, NS = ...
local SS = NS.SS

local Analyzer = {}
SS.Analyzer = Analyzer

local nextBridgeCache = {} -- [guideKey] = { nextGuide, nextName, nextGroup, bridgeQids = { [qid] = guideName } }

local function CollectGuideQuestRefs(g)
  local refs = {}      -- [qid] = true (any quest used/checked in this guide)
  local accepted = {}  -- [qid] = first step index accepted
  local neededPrior = {} -- [qid] = true (turned in, completed, or checked before being accepted in g)
  if not g or type(g.steps) ~= "table" then return refs, neededPrior end

  for idx, st in ipairs(g.steps) do
    if st and type(st.elements) == "table" then
      for _, el in ipairs(st.elements) do
        local tag = el and el.tag
        local qid = el and el.questId and math.abs(tonumber(el.questId) or 0) or 0
        if tag and qid > 0 then
          refs[qid] = true
          if tag == "accept" then
            if not accepted[qid] then accepted[qid] = idx end
          elseif tag == "turnin" or tag == "complete" or tag == "collect"
                 or tag == "isOnQuest" or tag == "isQuestComplete" or tag == "isQuestTurnedIn" then
            if not accepted[qid] or idx < accepted[qid] then
              neededPrior[qid] = true
            end
          end
        end
      end
    end
  end
  return refs, neededPrior
end

local function BuildNextGuideBridge(rxp, guide)
  if not rxp or not guide or not guide.next then return nil end
  local cacheKey = tostring(guide.key or (tostring(guide.group or "") .. "|" .. tostring(guide.name or "")))
  if nextBridgeCache[cacheKey] ~= nil then
    return nextBridgeCache[cacheKey] or nil
  end

  if type(rxp.ResolveNextGuide) ~= "function" then
    nextBridgeCache[cacheKey] = false
    return nil
  end

  local ok1, next1 = pcall(rxp.ResolveNextGuide, guide, guide.next)
  if not ok1 or type(next1) ~= "table" then
    nextBridgeCache[cacheKey] = false
    return nil
  end

  local upcoming = {}
  local seenG = { [guide] = true }
  local cur = next1
  for _ = 1, 3 do
    if not cur or seenG[cur] then break end
    seenG[cur] = true
    if not cur.steps and type(rxp.FetchGuide) == "function" then
      -- FetchGuide returns the parsed guide as a new table; `cur` itself never gains steps
      local ok, parsed = pcall(rxp.FetchGuide, rxp, cur)
      if ok and parsed then cur = parsed end
    end
    table.insert(upcoming, cur)
    if cur.next then
      local okN, nxt = pcall(rxp.ResolveNextGuide, cur, cur.next)
      cur = (okN and type(nxt) == "table") and nxt or nil
    else
      cur = nil
    end
  end

  local bridgeQids = {}
  local function MarkPreChain(startQid, targetName, depth)
    if depth > 4 or not startQid or startQid <= 0 then return end
    local pres = SS.GetQuestPreQuests(startQid)
    if pres then
      for pid in pairs(pres) do
        if not bridgeQids[pid] then
          bridgeQids[pid] = targetName
          MarkPreChain(pid, targetName, depth + 1)
        end
      end
    end
  end

  for _, ug in ipairs(upcoming) do
    local uName = ug.displayname or ug.name or "Next Guide"
    local refs, neededPrior = CollectGuideQuestRefs(ug)
    for qid in pairs(neededPrior) do
      if not bridgeQids[qid] then bridgeQids[qid] = uName end
      MarkPreChain(qid, uName, 1)
    end
    for qid in pairs(refs) do
      MarkPreChain(qid, uName, 1)
    end
  end

  local result = {
    nextGuide = next1,
    nextName = next1.displayname or next1.name or "Next Guide",
    nextGroup = next1.group or guide.group or "",
    bridgeQids = bridgeQids,
  }
  nextBridgeCache[cacheKey] = result
  return result
end

-- Hard-protected quest IDs that should NEVER be skipped even in Express / Outleveled mode
-- (e.g. WoW Forever Cozy Sleeping Bag +3% XP chain, Horde & Alliance)
local ESSENTIAL_QUEST_IDS = {
  [79007] = true, -- ...and that note you found (Horde Sleeping Bag)
  [79008] = true, -- ...and that note you found (Alliance Sleeping Bag)
  [79192] = true, -- Stepping Stones
  [79980] = true, -- Scramble
  [79974] = true, -- Wet Job
  [79975] = true, -- Eagle's Fist
  [79976] = true, -- This Must Be The Place (Cozy Sleeping Bag reward!)
}

local ESSENTIAL_KEYWORDS = {
  "sleeping bag", "attune", "attunement", "riding", "mount", "flight",
  "totem", "stance", "bear form", "aquatic form", "cat form", "travel form",
  "summon ", "voidwalker", "succubus", "felhunter", "verigan", "whirlwind",
  "redemption", "tome of ", "key", "scepter", "mallet", "onyxia", "molten core",
  "camping 101", "artisan ", "expert ", "journeyman ", "master ",
}

local ESSENTIAL_STEP_TAGS = {
  fp = true,
  home = true,
  fly = true,
  hs = true,
  zone = true,
  train = true,
  skill = true,
  bankdeposit = true,
  bankwithdraw = true,
}

local NON_ORPHAN_ACTION_TAGS = {
  xp = true,
  vendor = true,
  buy = true,
  money = true,
  collect = true,
}

local CLASS_NAMES = {
  "Paladin", "Warlock", "Warrior", "Mage", "Priest", "Rogue", "Hunter", "Druid", "Shaman"
}

local function IsSingleClassApplies(applies)
  if type(applies) ~= "string" or applies == "" then return false end
  if applies:find("!") then return false end
  local count = 0
  for _, cls in ipairs(CLASS_NAMES) do
    if applies:find(cls, 1, true) then
      count = count + 1
    end
  end
  return count == 1
end

local function MatchesEssentialKeyword(title)
  if type(title) ~= "string" or title == "" then return false end
  local low = string.lower(title)
  for _, kw in ipairs(ESSENTIAL_KEYWORDS) do
    if string.find(low, kw, 1, true) then
      return true
    end
  end
  return false
end

local function ParseGuideLevelBracket(guideName)
  if type(guideName) ~= "string" or guideName == "" then return nil, nil end
  local a, b = guideName:match("(%d+)%s*%-%s*(%d+)")
  a, b = tonumber(a), tonumber(b)
  if a and b and a >= 1 and b >= a and b <= 70 then
    return a, b
  end
  local single = tonumber(guideName:match("(%d+)%+"))
  if single and single >= 1 and single <= 70 then
    return single, single + 2
  end
  return nil, nil
end

local function ParseXpElementTarget(el, playerXpMax, bracketStart, bracketEnd)
  if not el or el.tag ~= "xp" or el.reverseLogic then return nil end
  -- Ignore conditional step-skipping guards like `.xp >18,1` or `.xp <15,1`
  if el.skipstep or el.textOnly then return nil end
  local lvl = tonumber(el.level)
  if not lvl or lvl < 1 or lvl > 70 then return nil end
  -- Ignore outlier XP anchors outside the guide's stated level bracket
  if bracketEnd and lvl > (bracketEnd + 1) then return nil end
  if bracketStart and lvl < (bracketStart - 2) then return nil end
  local xpOff = tonumber(el.xp) or 0
  if xpOff == 0 then
    return lvl
  elseif xpOff > 0 and xpOff < 1 then
    return lvl + xpOff
  elseif xpOff >= 1 then
    local denom = math.max(1000, playerXpMax or 10000)
    return lvl + math.min(0.99, xpOff / denom)
  elseif xpOff < 0 then
    local denom = math.max(1000, playerXpMax or 10000)
    return math.max(lvl - 0.99, lvl + (xpOff / denom))
  end
  return lvl
end

local function ExtractStepGoto(step)
  if not step or type(step.elements) ~= "table" then return nil end
  for _, el in ipairs(step.elements) do
    if el and (el.wx or el.x) and (el.wy or el.y) then
      return {
        wx = tonumber(el.wx),
        wy = tonumber(el.wy),
        x = tonumber(el.x),
        y = tonumber(el.y),
        zone = el.zone,
      }
    end
  end
  return nil
end

local function DistanceYards(p1, p2)
  if not p1 or not p2 then return nil end
  if p1.wx and p1.wy and p2.wx and p2.wy then
    -- Same zone/continent world coords are in exact WoW yards
    if p1.zone and p2.zone and p1.zone ~= p2.zone then
      return nil
    end
    local dx = p1.wx - p2.wx
    local dy = p1.wy - p2.wy
    return math.sqrt(dx * dx + dy * dy)
  end
  if p1.zone and p2.zone and p1.zone == p2.zone and p1.x and p1.y and p2.x and p2.y then
    -- Fallback: ~35 yards per zone-percent coordinate unit in Classic zones
    local dx = (p1.x - p2.x) * 35
    local dy = (p1.y - p2.y) * 35
    return math.sqrt(dx * dx + dy * dy)
  end
  return nil
end

local function CleanElementTitle(el)
  if not el then return nil end
  if type(el.title) == "string" and el.title ~= "" then
    return el.title
  end
  if type(el.text) == "string" and el.text ~= "" then
    local stripped = el.text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", "")
    stripped = stripped:gsub("^%s*Accept%s+", ""):gsub("^%s*Turn in%s+", ""):gsub("^%s*Complete%s+", "")
    stripped = stripped:gsub("^%s+", ""):gsub("%s+$", "")
    if stripped ~= "" and stripped ~= "*quest*" then
      return stripped
    end
  end
  return nil
end

-- Build piecewise-linear expected level curve across guide steps 1..totalSteps
local function BuildExpectedLevelCurve(guide, totalSteps, playerXpMax)
  local anchors = {}
  local startLvl, endLvl = ParseGuideLevelBracket(guide and guide.name or "")

  if guide and type(guide.steps) == "table" then
    for idx, st in ipairs(guide.steps) do
      if st and not st.optional and type(st.elements) == "table" then
        for _, el in ipairs(st.elements) do
          local target = ParseXpElementTarget(el, playerXpMax, startLvl, endLvl)
          if target then
            table.insert(anchors, { step = idx, level = target })
          end
        end
      end
    end
  end

  if startLvl then
    if #anchors == 0 or anchors[1].step > 3 then
      table.insert(anchors, 1, { step = 1, level = startLvl })
    end
  end
  if endLvl and totalSteps > 0 then
    if #anchors == 0 or anchors[#anchors].step < totalSteps - 2 then
      table.insert(anchors, { step = totalSteps, level = endLvl })
    end
  end

  table.sort(anchors, function(a, b) return a.step < b.step end)

  -- Enforce monotonic non-decreasing expected level
  for i = 2, #anchors do
    if anchors[i].level < anchors[i - 1].level then
      anchors[i].level = anchors[i - 1].level
    end
  end

  local function expectedAt(stepIdx)
    if #anchors == 0 then return nil end
    if stepIdx <= anchors[1].step then return anchors[1].level end
    if stepIdx >= anchors[#anchors].step then return anchors[#anchors].level end
    for i = 1, #anchors - 1 do
      local a, b = anchors[i], anchors[i + 1]
      if stepIdx >= a.step and stepIdx <= b.step then
        if b.step == a.step then return b.level end
        local t = (stepIdx - a.step) / (b.step - a.step)
        return a.level + (b.level - a.level) * t
      end
    end
    return anchors[#anchors].level
  end

  return expectedAt, startLvl, endLvl, anchors
end

-- Main guide analysis snapshot
function Analyzer.Analyze(peerCurve)
  local db, charDB = SS.EnsureDB()
  local rxp = SS.GetRXPAddon()
  local guide = rxp and rxp.currentGuide or nil
  local curStep = (RXPCData and tonumber(RXPCData.currentStep)) or 1
  local guideName = (guide and guide.name) or (RXPCData and RXPCData.currentGuideName) or ""
  local guideGroup = (guide and guide.group) or (RXPCData and RXPCData.currentGuideGroup) or ""
  local steps = (guide and type(guide.steps) == "table") and guide.steps or {}
  local totalSteps = #steps

  local level = (type(UnitLevel) == "function" and UnitLevel("player")) or 1
  local xp = (type(UnitXP) == "function" and UnitXP("player")) or 0
  local xpMax = math.max(1, (type(UnitXPMax) == "function" and UnitXPMax("player")) or 1)
  local rested = (type(GetXPExhaustion) == "function" and GetXPExhaustion()) or 0
  local currentLevelFrac = level + (xp / xpMax)
  local restedFrac = math.min(1.5, math.max(0, rested / xpMax))
  local restedBonus = restedFrac * (tonumber(db.restedWeight) or 0.55)

  local expectedAt, bracketStart, bracketEnd, anchors = BuildExpectedLevelCurve(guide, totalSteps, xpMax)
  local expectedNow = expectedAt(curStep)
  local expectedEnd = (totalSteps > 0) and expectedAt(totalSteps) or bracketEnd

  local aheadNow = expectedNow and (currentLevelFrac - expectedNow) or 0
  local aheadProjected = aheadNow + restedBonus

  -- Party / DualBox safety: use the lower effective surplus so we never skip quests needed by trailing buddy
  local effectiveAhead = aheadProjected
  local limitedByPeer = false
  if db.partySync and type(peerCurve) == "table" and type(peerCurve.aheadProjected) == "number" then
    if peerCurve.aheadProjected < effectiveAhead then
      effectiveAhead = peerCurve.aheadProjected
      limitedByPeer = true
    end
  end

  local outleveledThreshold = tonumber(db.outleveledThreshold) or 2.0
  local nextBridge = BuildNextGuideBridge(rxp, guide)
  local bridgeQids = (nextBridge and nextBridge.bridgeQids) or {}
  local isOutleveled = (nextBridge ~= nil) and (
    (expectedNow ~= nil and effectiveAhead >= outleveledThreshold)
    or (bracketEnd ~= nil and not limitedByPeer and currentLevelFrac >= (bracketEnd + 0.50))
    or (bracketEnd ~= nil and limitedByPeer and effectiveAhead >= outleveledThreshold)
  )
  local expressActive = isOutleveled and (db.expressMode == true)

  -- RestedXP's dungeon guides all have "dungeon" in their category name
  local isDungeonGuide = guideGroup:lower():find("dungeon") ~= nil
  local protectDungeonChains = db.protectDungeonChains == SS.DUNGEON_CHAINS.ON
    or (db.protectDungeonChains == SS.DUNGEON_CHAINS.AUTO and isDungeonGuide and not expressActive)

  -- 1. Walk all steps from curStep..totalSteps and collect quest metadata + step summaries
  local quests = {}
  local stepMeta = {}
  local guideQuestSet = {}
  local referencedPrereqs = {}
  local requiredLabels = {}
  local guideChainNext = {} -- [qid] = nextQid from same-step turnin -> accept handoffs
  local followUps = {}      -- [qid] = list of quests in this guide that require qid

  for idx = 1, totalSteps do
    local st = steps[idx]
    if st and st.requires then
      requiredLabels[st.requires] = true
    end
  end

  for idx = 1, totalSteps do
    local st = steps[idx]
    local isRequiredByLater = (st and st.label and requiredLabels[st.label]) and true or false
    local elemCount = (st and type(st.elements) == "table") and #st.elements or 0
    local sm = {
      index = idx,
      optional = (st and st.optional == true) or false,
      sticky = (st and st.sticky == true) or false,
      completewith = (st and st.completewith ~= nil) or false,
      isPassiveAlongWay = (st and st.sticky == true and st.completewith ~= nil and not isRequiredByLater) or false,
      loop = (st and st.loop == true) or false,
      requires = (st and type(st.requires) == "string" and st.requires ~= "") and st.requires or nil,
      elementCount = elemCount,
      isEmptyPlaceholder = (st and st.optional == true and elemCount == 0) and true or false,
      gotoPoint = ExtractStepGoto(st),
      qids = {},
      qidSet = {},
      hasEssential = false,
      hasFP = false,
      hasNonOrphanAction = false,
      hasAccept = false,
      hasComplete = false,
      hasTurnin = false,
      hasCollect = false,
      hasVendorOrBuy = false,
      acceptQids = {},
      acceptSet = {},
      completeQids = {},
      turninQids = {},
    }

    if st and type(st.elements) == "table" then
      -- Pre-scan step for vendor/buy hints so vendor purchases aren't misclassified as RNG mob-drop grinds
      for _, el in ipairs(st.elements) do
        if el then
          local tag = el.tag
          if tag == "buy" or tag == "vendor" then
            sm.hasVendorOrBuy = true
            break
          end
          local txt = type(el.text) == "string" and string.lower(el.text) or ""
          if txt ~= "" and (txt:find("buy ", 1, true) or txt:find("purchase ", 1, true) or txt:find("from vendor", 1, true)) then
            sm.hasVendorOrBuy = true
            break
          end
        end
      end
      for _, el in ipairs(st.elements) do
        if el and el.tag then
          if ESSENTIAL_STEP_TAGS[el.tag] then
            sm.hasEssential = true
            if el.tag == "fp" then sm.hasFP = true end
          end
          if NON_ORPHAN_ACTION_TAGS[el.tag] then
            sm.hasNonOrphanAction = true
          end
          if (el.tag == "isQuestTurnedIn" or el.tag == "isOnQuest") and el.questId then
            local refId = math.abs(tonumber(el.questId) or 0)
            if refId > 0 then referencedPrereqs[refId] = true end
          end
          local qid = el.questId and math.abs(tonumber(el.questId) or 0) or 0
          if qid > 0 then
            guideQuestSet[qid] = true
            if not sm.qidSet[qid] then
              sm.qidSet[qid] = true
              table.insert(sm.qids, qid)
            end
            local q = quests[qid]
            if not q then
              q = {
                qid = qid,
                name = SS.GetQuestTitle(qid, CleanElementTitle(el)),
                questLevel = SS.GetQuestLevel(qid),
                firstStep = idx,
                acceptStep = nil,
                acceptSteps = {},
                completeSteps = {},
                turninStep = nil,
                allSteps = {},
                gotoPoints = {},
                isOptional = false,
                isLoop = false,
                isCollect = false,
                isVendorCollect = false,
                hasCombatComplete = false,
                isClassOnly = false,
                hasEssentialStep = false,
                sharedWithOtherQuest = false,
                chainFollowup = false,
              }
              quests[qid] = q
            else
              if q.name == ("Quest #" .. tostring(qid)) then
                local better = CleanElementTitle(el)
                if better then q.name = better end
              end
            end

            table.insert(q.allSteps, idx)
            if sm.optional then q.isOptional = true end
            if sm.loop then q.isLoop = true end
            if IsSingleClassApplies(st.applies) or IsSingleClassApplies(el.applies) then
              q.isClassOnly = true
            end
            if sm.gotoPoint then
              table.insert(q.gotoPoints, { step = idx, pt = sm.gotoPoint, tag = el.tag })
            end

            if el.tag == "accept" then
              sm.hasAccept = true
              if not sm.acceptSet[qid] then
                sm.acceptSet[qid] = true
                table.insert(sm.acceptQids, qid)
              end
              table.insert(q.acceptSteps, idx)
              if not q.acceptStep or idx < q.acceptStep then q.acceptStep = idx end
            elseif el.tag == "complete" then
              sm.hasComplete = true
              q.hasCombatComplete = true
              table.insert(sm.completeQids, qid)
              table.insert(q.completeSteps, idx)
            elseif el.tag == "collect" then
              sm.hasCollect = true
              if sm.hasVendorOrBuy then
                q.isVendorCollect = true
              else
                q.isCollect = true
              end
              table.insert(q.completeSteps, idx)
            elseif el.tag == "turnin" then
              sm.hasTurnin = true
              table.insert(sm.turninQids, qid)
              if not q.turninStep or idx > q.turninStep then q.turninStep = idx end
            end
          end
        end
      end
    end

    -- Detect immediate chain handoff inside the same step (turnin A + accept B in one step)
    if #sm.turninQids > 0 and #sm.acceptQids > 0 then
      for _, tQid in ipairs(sm.turninQids) do
        if quests[tQid] then
          quests[tQid].chainFollowup = true
        end
        if #sm.turninQids == 1 and #sm.acceptQids == 1 and sm.acceptQids[1] ~= tQid then
          guideChainNext[tQid] = sm.acceptQids[1]
        end
      end
    end

    stepMeta[idx] = sm
  end

  -- 2. Cross-reference QuestieDB chain links & reverse preQuest links within this guide
  for qid, q in pairs(quests) do
    if referencedPrereqs[qid] then
      q.chainFollowup = true
    end
    local nxt = SS.GetQuestNextInChain(qid)
    if nxt and nxt > 0 then
      -- Protect chain prerequisites (especially if next quest is in this guide or exists as a real chain!)
      q.chainFollowup = true
    end
    local pres = SS.GetQuestPreQuests(qid)
    if pres then
      for preId in pairs(pres) do
        if quests[preId] then
          quests[preId].chainFollowup = true
          followUps[preId] = followUps[preId] or {}
          table.insert(followUps[preId], qid)
        end
      end
    end
    for _, sIdx in ipairs(q.allSteps) do
      local sm = stepMeta[sIdx]
      if sm and sm.hasEssential then
        q.hasEssentialStep = true
      end
    end
  end

  -- Returns the longest chain that starts at `qid`: its quest IDs, then the names of all but the first.
  local tracedChains = {} -- [qid] = { ids, names } once traced; false while it is being traced

  local function TraceChain(qid)
    local traced = tracedChains[qid]
    if traced then return traced.ids, traced.names end
    if traced == false then return {}, {} end -- the quest data loops back to a quest already on this path
    tracedChains[qid] = false

    local nextQuests = { guideChainNext[qid] or SS.GetQuestNextInChain(qid) }
    for _, followUp in ipairs(followUps[qid] or {}) do table.insert(nextQuests, followUp) end
    table.sort(nextQuests) -- so equally long branches are always tried in the same order

    local longestBranch = {}
    for _, nextQid in ipairs(nextQuests) do
      local branch = TraceChain(nextQid)
      if #branch > #longestBranch then longestBranch = branch end
    end

    local ids, names = { qid }, {}
    for i = 1, math.min(#longestBranch, 8) do
      local followUp = longestBranch[i]
      ids[i + 1] = followUp
      names[i] = (quests[followUp] and quests[followUp].name) or SS.GetQuestTitle(followUp)
    end
    tracedChains[qid] = { ids = ids, names = names }
    return ids, names
  end

  local function ChainHasEssential(chainIds)
    for _, cid in ipairs(chainIds) do
      if ESSENTIAL_QUEST_IDS[cid] then return true end
      local cq = quests[cid]
      local cName = (cq and cq.name) or SS.GetQuestTitle(cid)
      if MatchesEssentialKeyword(cName) then return true end
      if cq and (cq.isClassOnly or cq.hasEssentialStep) then return true end
    end
    return false
  end

  -- 3. Identify hard-mandatory steps (steps we will NEVER skip) so we can measure detour distances accurately
  local mandatoryGotoSteps = {}
  for idx = curStep, totalSteps do
    local sm = stepMeta[idx]
    if sm and sm.gotoPoint then
      local isMandatory = sm.hasEssential
      if not isMandatory then
        for _, qid in ipairs(sm.qids) do
          local q = quests[qid]
          if q then
            local chainIds = TraceChain(qid)
            if (#chainIds >= 3) or ESSENTIAL_QUEST_IDS[qid] or q.isClassOnly or MatchesEssentialKeyword(q.name) or charDB.keptQuests[qid] then
              isMandatory = true
              break
            end
          end
        end
      end
      if isMandatory then
        table.insert(mandatoryGotoSteps, { step = idx, pt = sm.gotoPoint })
      end
    end
  end

  -- 4. Score upcoming (and currently active sticky / incomplete grind) quests for skippability
  local activeStepQids = {}
  local activeStepsList = rxp and rxp.RXPFrame and rxp.RXPFrame.activeSteps
  if type(activeStepsList) == "table" then
    for _, ast in ipairs(activeStepsList) do
      if ast and ast.active and type(ast.elements) == "table" then
        for _, el in ipairs(ast.elements) do
          local aqid = el and el.questId and math.abs(tonumber(el.questId) or 0) or 0
          if aqid > 0 then
            activeStepQids[aqid] = ast.index or curStep
          end
        end
      end
    end
  end

  local candidates = {}
  local candidateByQid = {}
  local freeRadius = tonumber(db.freeRadiusYards) or 120
  local minDetour = tonumber(db.minDetourYards) or 240
  local greenDelta = tonumber(db.greenLevelDelta) or 4

  for qid, q in pairs(quests) do
    local lastStep = q.allSteps[#q.allSteps] or q.firstStep
    local hasRemainingComplete = false
    local nextActionStep = q.acceptStep or q.firstStep
    for _, sIdx in ipairs(q.completeSteps) do
      if sIdx >= curStep then
        hasRemainingComplete = true
        if not q.acceptStep or q.acceptStep < curStep then
          nextActionStep = sIdx
        end
        break
      end
    end
    local isActiveSticky = (activeStepQids[qid] ~= nil)
    if isActiveSticky and nextActionStep < curStep then
      nextActionStep = activeStepQids[qid] or curStep
    end
    local isUpcoming = isActiveSticky or (q.acceptStep and q.acceptStep >= curStep) or hasRemainingComplete or (lastStep >= curStep and q.firstStep >= curStep)
    local alreadyActive = SS.IsOnQuest(qid)
    local readyToTurnIn = alreadyActive and SS.IsQuestReadyToTurnIn(qid)
    local progress = alreadyActive and SS.GetQuestProgress(qid) or nil
    local almostThreshold = tonumber(db.almostDonePct) or 0.70
    local isAlmostDone = false
    if progress and progress.required > 0 then
      if progress.pct >= almostThreshold or (progress.remaining <= 2 and progress.pct >= 0.50) then
        isAlmostDone = true
      end
    end
    q.progress = progress
    q.isAlmostDone = isAlmostDone
    local alreadyDone = SS.IsQuestCompleted(qid)
    local isKept = (charDB.keptQuests[qid] == true)
    local isSkipped = (charDB.skippedQuests[qid] ~= nil)

    local chainIds, followNames = TraceChain(qid)
    local isLongChain = (#chainIds >= 3)
    local isShortChain = (#chainIds == 2)
    local bridgeTarget = bridgeQids[qid]
    if not bridgeTarget then
      for _, cid in ipairs(chainIds) do
        if bridgeQids[cid] then
          bridgeTarget = bridgeQids[cid]
          break
        end
      end
    end
    local isBridgeQuest = (bridgeTarget ~= nil)
    local isHardEssential = ESSENTIAL_QUEST_IDS[qid] or q.isClassOnly or q.hasEssentialStep or MatchesEssentialKeyword(q.name) or ChainHasEssential(chainIds)
      or (protectDungeonChains and SS.LeadsToDungeon(qid))
    local isEssential = isHardEssential or isBridgeQuest or ((not expressActive) and isLongChain)
    q.isEssential = isEssential
    q.isBridgeQuest = isBridgeQuest
    q.bridgeTarget = bridgeTarget
    q.isLongChain = isLongChain
    q.readyToTurnIn = readyToTurnIn

    -- Never suggest skipping completed / ready-to-turn-in / almost-done / kept / essential / bridge / (normal-mode) long-chain quests
    if isUpcoming and not alreadyDone and not readyToTurnIn and not isAlmostDone and not isKept and not isEssential then
      -- Check if every complete step shares a step with a mandatory/other quest or is within freeRadius of a mandatory step
      local maxDetour = 0
      local hasSharedComplete = false
      local evaluatedAnyGoto = false

      local checkSteps = (#q.completeSteps > 0) and q.completeSteps or q.allSteps
      for _, sIdx in ipairs(checkSteps) do
        local sm = stepMeta[sIdx]
        if sm then
          for _, otherQid in ipairs(sm.qids) do
            if otherQid ~= qid and not charDB.skippedQuests[otherQid] then
              hasSharedComplete = true
            end
          end
          if sm.gotoPoint then
            local nearest = nil
            for _, m in ipairs(mandatoryGotoSteps) do
              if math.abs(m.step - sIdx) <= 14 then
                local d = DistanceYards(sm.gotoPoint, m.pt)
                if d and (not nearest or d < nearest) then
                  nearest = d
                end
              end
            end
            if not nearest then
              for delta = -6, 6 do
                local nIdx = sIdx + delta
                if nIdx >= 1 and nIdx <= totalSteps and nIdx ~= sIdx then
                  local nsm = stepMeta[nIdx]
                  if nsm and nsm.gotoPoint and not nsm.qidSet[qid] then
                    local d = DistanceYards(sm.gotoPoint, nsm.gotoPoint)
                    if d and (not nearest or d < nearest) then
                      nearest = d
                    end
                  end
                end
              end
            end
            if nearest then
              evaluatedAnyGoto = true
              if nearest > maxDetour then
                maxDetour = nearest
              end
            end
          end
        end
      end

      -- Quick freebie check: instant accept+turnin (e.g. vendor-buy turn-in like Fishin' Time) or zero-combat delivery right along the route
      local isInstantTurnin = (q.acceptStep ~= nil and q.turninStep ~= nil and q.acceptStep == q.turninStep)
      local isEasyFreebie = (not expressActive) and (not q.hasCombatComplete) and (not q.isCollect) and (not q.isLoop)
        and (isInstantTurnin or q.isVendorCollect or #q.completeSteps == 0)
        and ((not evaluatedAnyGoto) or maxDetour <= 200)
      q.isEasyFreebie = isEasyFreebie

      -- "Basically free" overlap check: bundled with another quest or zero detour (unless #optional, #loop grind, or Express Mode)
      local isFreeOverlap = (not expressActive) and (not q.isOptional) and (not q.isLoop) and (hasSharedComplete or (evaluatedAnyGoto and maxDetour <= freeRadius))
      q.isFreeOverlap = isFreeOverlap
      q.isAlongWayBonus = isFreeOverlap and (not isEasyFreebie) and (not isEssential) and (not readyToTurnIn) and (not isKept)
      q.computedDetour = math.floor(maxDetour + 0.5)

      if not isFreeOverlap and not isEasyFreebie then
        local score = 0
        local reasons = {}

        if expressActive then
          score = score + 50
          table.insert(reasons, "Outleveled (local only)")
        end
        if q.isOptional then
          score = score + 45
          table.insert(reasons, "Optional")
        end
        if q.isLoop then
          score = score + 40
          table.insert(reasons, "Grind loop")
        end
        if maxDetour >= minDetour then
          score = score + 40
          table.insert(reasons, string.format("~%dyd detour", math.floor(maxDetour + 0.5)))
        elseif maxDetour >= (minDetour * 0.65) then
          score = score + 20
          table.insert(reasons, string.format("~%dyd side trip", math.floor(maxDetour + 0.5)))
        end
        if q.questLevel and q.questLevel <= (level - greenDelta) then
          score = score + 30
          table.insert(reasons, string.format("Green Lv%d", q.questLevel))
        end
        if q.isCollect then
          score = score + 20
          table.insert(reasons, "Collect/RNG")
        end
        if isShortChain then
          table.insert(reasons, "2-part filler")
        end
        if alreadyActive then
          if progress and progress.required > 0 then
            table.insert(reasons, string.format("In log (%d/%d)", progress.fulfilled, progress.required))
          else
            table.insert(reasons, "In log")
          end
        end

        if score >= 30 then
          local cand = {
            qid = qid,
            name = q.name,
            questLevel = q.questLevel,
            acceptStep = nextActionStep,
            score = score,
            detourYards = math.floor(maxDetour + 0.5),
            reasons = reasons,
            reasonText = table.concat(reasons, " • "),
            isSkipped = isSkipped,
            isOptional = q.isOptional,
            isLoop = q.isLoop,
            isOnQuest = alreadyActive,
            chainIds = chainIds,
            followNames = followNames,
          }
          table.insert(candidates, cand)
          candidateByQid[qid] = cand
        end
      end
    end
  end

  table.sort(candidates, function(a, b)
    if a.isSkipped ~= b.isSkipped then return not a.isSkipped end
    if a.acceptStep ~= b.acceptStep then return a.acceptStep < b.acceptStep end
    return a.score > b.score
  end)

  -- 5. Detect Orphan / Missing-Quest Steps (e.g. Turnin/Complete for a quest you don't have + follow-ups blocked by missing prereq)
  local orphanSteps = {}
  local reachableQids = {} -- quest IDs currently owned, completed, or accepted cleanly at >= curStep

  -- Pass A: seed with quests currently in log or already completed
  for qid in pairs(quests) do
    if SS.IsOnQuest(qid) or SS.IsQuestCompleted(qid) then
      reachableQids[qid] = true
    end
  end

  local function IsPrereqSatisfied(pid)
    if not pid or pid <= 0 then return true end
    if reachableQids[pid] then return true end
    if SS.IsQuestCompleted(pid) or SS.IsOnQuest(pid) then
      reachableQids[pid] = true
      return true
    end
    return false
  end

  local function CheckAcceptBlocked(qid, sameStepTurninSet)
    if reachableQids[qid] then return false, nil end
    local singleList, groupList = SS.GetQuestPreQuestLists(qid)
    if groupList then
      for _, pid in ipairs(groupList) do
        if not IsPrereqSatisfied(pid) then
          return true, pid
        end
      end
    end
    if singleList then
      local anyOk = false
      local firstMissing = nil
      for _, pid in ipairs(singleList) do
        if IsPrereqSatisfied(pid) then
          anyOk = true
          break
        elseif not firstMissing then
          firstMissing = pid
        end
      end
      if not anyOk then
        return true, firstMissing
      end
    end
    -- Also check QuestieDB nextQuestInChain from a missing same-step turn-in
    if sameStepTurninSet then
      for tQid in pairs(sameStepTurninSet) do
        if not IsPrereqSatisfied(tQid) and SS.GetQuestNextInChain(tQid) == qid then
          return true, tQid
        end
      end
    end
    return false, nil
  end

  -- Pass B: walk forward from curStep..totalSteps propagating reachability and flagging impossible steps
  for idx = curStep, totalSteps do
    local sm = stepMeta[idx]
    if sm and #sm.qids > 0 then
      local turninSet = {}
      for _, tQid in ipairs(sm.turninQids) do turninSet[tQid] = true end

      local allImpossible = (not sm.hasEssential) and (not sm.hasNonOrphanAction)
      local anyMissingOrBlocked = false
      local primaryMissingQid = nil
      local missingChainSet = {}
      local missingReason = nil

      -- Evaluate accepts on this step first (so reachability propagates to later steps)
      local stepAcceptBlocked = {}
      for _, aQid in ipairs(sm.acceptQids) do
        if charDB.skippedQuests[aQid] then
          stepAcceptBlocked[aQid] = true
        else
          local blocked, missingPre = CheckAcceptBlocked(aQid, turninSet)
          if blocked then
            stepAcceptBlocked[aQid] = true
            anyMissingOrBlocked = true
            missingChainSet[aQid] = true
            if missingPre then missingChainSet[missingPre] = true end
            if not primaryMissingQid then
              primaryMissingQid = missingPre or aQid
              missingReason = "Missing prereq (" .. SS.GetQuestTitle(missingPre or aQid) .. ") — not in quest log"
            end
          else
            reachableQids[aQid] = true
            allImpossible = false
          end
        end
      end

      -- Evaluate completes and turnins on this step
      local actionQids = {}
      for _, cQid in ipairs(sm.completeQids) do table.insert(actionQids, cQid) end
      for _, tQid in ipairs(sm.turninQids) do table.insert(actionQids, tQid) end

      for _, qid in ipairs(actionQids) do
        if charDB.skippedQuests[qid] then
          -- already skipped
        elseif IsPrereqSatisfied(qid) then
          allImpossible = false
        else
          anyMissingOrBlocked = true
          missingChainSet[qid] = true
          if not primaryMissingQid then
            primaryMissingQid = qid
            missingReason = "Not in your quest log — nothing to complete or turn in"
          end
        end
      end

      -- Must have at least one real accept/complete/turnin action (ignore pure text/info steps)
      if allImpossible and anyMissingOrBlocked and (#sm.acceptQids > 0 or #actionQids > 0) then
        local qidList = {}
        local seenM = {}
        if primaryMissingQid then
          local cIds = TraceChain(primaryMissingQid)
          for _, cid in ipairs(cIds) do
            if not seenM[cid] then seenM[cid] = true; table.insert(qidList, cid) end
          end
        end
        for mqid in pairs(missingChainSet) do
          local cIds = TraceChain(mqid)
          for _, cid in ipairs(cIds) do
            if not seenM[cid] then seenM[cid] = true; table.insert(qidList, cid) end
          end
        end
        for _, sqid in ipairs(sm.qids) do
          if not seenM[sqid] then seenM[sqid] = true; table.insert(qidList, sqid) end
        end

        local pName = primaryMissingQid and ((quests[primaryMissingQid] and quests[primaryMissingQid].name) or SS.GetQuestTitle(primaryMissingQid)) or "Missing Quest"
        orphanSteps[idx] = {
          step = idx,
          primaryQid = primaryMissingQid or sm.qids[1],
          name = pName,
          chainIds = qidList,
          reasonText = missingReason or "Not in your quest log",
        }
      end
    end
  end

  -- 6. Collect remaining bridge items needed before safely jumping to next guide
  local bridgeItems = {}
  local seenBridgeKey = {}
  if nextBridge then
    for idx = curStep, totalSteps do
      local sm = stepMeta[idx]
      if sm then
        if sm.hasFP then
          local key = "fp:" .. tostring(idx)
          if not seenBridgeKey[key] then
            seenBridgeKey[key] = true
            table.insert(bridgeItems, { kind = "fp", step = idx, label = "Flight Path (Step " .. tostring(idx) .. ")" })
          end
        end
        for _, qid in ipairs(sm.qids) do
          local q = quests[qid]
          if q and not SS.IsQuestCompleted(qid) and not charDB.skippedQuests[qid] then
            local orphanAtStep = orphanSteps[idx]
            if q.isBridgeQuest and not orphanAtStep then
              local key = "q:" .. tostring(qid)
              if not seenBridgeKey[key] then
                seenBridgeKey[key] = true
                table.insert(bridgeItems, { kind = "bridge", step = idx, qid = qid, label = "Chain: " .. tostring(q.name) })
              end
            elseif q.readyToTurnIn and sm.hasTurnin then
              local key = "ti:" .. tostring(qid)
              if not seenBridgeKey[key] then
                seenBridgeKey[key] = true
                table.insert(bridgeItems, { kind = "turnin", step = idx, qid = qid, label = "Turn-in: " .. tostring(q.name) })
              end
            elseif (ESSENTIAL_QUEST_IDS[qid] or q.isClassOnly or MatchesEssentialKeyword(q.name)) and not orphanAtStep then
              local key = "ess:" .. tostring(qid)
              if not seenBridgeKey[key] then
                seenBridgeKey[key] = true
                local tagLabel = ESSENTIAL_QUEST_IDS[qid] and ("Sleeping Bag: " .. tostring(q.name)) or ("Essential: " .. tostring(q.name))
                table.insert(bridgeItems, { kind = "essential", step = idx, qid = qid, label = tagLabel })
              end
            end
          end
        end
      end
    end
  end

  local currentStepOrphan = orphanSteps[curStep]

  -- Check if the CURRENT step is a recommended skip candidate + build transparent "Current Quest" explanation!
  local currentStepSkip = nil
  local currentStepInfo = nil
  local curSm = stepMeta[curStep]
  if curSm and #curSm.qids > 0 then
    local primaryQid = nil
    if currentStepOrphan and currentStepOrphan.primaryQid then
      primaryQid = currentStepOrphan.primaryQid
    end
    if not primaryQid then
      for _, qid in ipairs(curSm.qids) do
        if candidateByQid[qid] and not charDB.skippedQuests[qid] then
          currentStepSkip = candidateByQid[qid]
          primaryQid = qid
          break
        end
      end
    end
    if not primaryQid then
      primaryQid = curSm.qids[1]
    end

    local q = quests[primaryQid]
    if q or currentStepOrphan then
      local qName = (q and q.name) or (currentStepOrphan and currentStepOrphan.name) or SS.GetQuestTitle(primaryQid)
      local chainIds, followNames = TraceChain(primaryQid)
      if currentStepOrphan and currentStepOrphan.chainIds and #currentStepOrphan.chainIds > #chainIds then
        chainIds = currentStepOrphan.chainIds
      end
      local isSkipped = (charDB.skippedQuests[primaryQid] ~= nil)
      local isKept = (charDB.keptQuests[primaryQid] == true)
      local isOnQuest = SS.IsOnQuest(primaryQid)
      local isEssential = ESSENTIAL_QUEST_IDS[primaryQid] or (q and (q.isClassOnly or q.hasEssentialStep or MatchesEssentialKeyword(q.name)) or false)
      local cand = candidateByQid[primaryQid]
      local reasonText
      if currentStepOrphan then
        reasonText = "Missing: " .. tostring(currentStepOrphan.reasonText)
      elseif isSkipped then
        reasonText = "Skipped (" .. tostring(charDB.skippedQuests[primaryQid].reason or "manual") .. ")"
      elseif cand then
        reasonText = "Recommended skip: " .. tostring(cand.reasonText)
      elseif isKept then
        reasonText = "Kept by you (pinned)"
      else
        local keepReasons = {}
        if q.isAlmostDone and q.progress then
          table.insert(keepReasons, string.format("Almost done (%d/%d • %d%%) — finish it!",
            q.progress.fulfilled, q.progress.required, math.floor(q.progress.pct * 100 + 0.5)))
        elseif SS.IsQuestReadyToTurnIn(primaryQid) then
          table.insert(keepReasons, "Ready to turn in!")
        end
        if q.isBridgeQuest then
          table.insert(keepReasons, "Needed for " .. tostring(q.bridgeTarget or "next guide"))
        end
        if #followNames > 0 then
          local preview = followNames[1]
          if #followNames == 2 then
            preview = preview .. " -> " .. followNames[2]
          elseif #followNames > 2 then
            preview = preview .. " -> " .. followNames[2] .. " (+" .. tostring(#followNames - 2) .. ")"
          end
          table.insert(keepReasons, "Chain starter (" .. preview .. ")")
        elseif q.chainFollowup then
          table.insert(keepReasons, "Part of a quest chain")
        end
        if protectDungeonChains and SS.LeadsToDungeon(primaryQid) then
          table.insert(keepReasons, "Leads to a dungeon quest")
        end
        if ESSENTIAL_QUEST_IDS[primaryQid] then
          table.insert(keepReasons, "Cozy Sleeping Bag (+3% XP) chain")
        elseif q.isClassOnly then
          table.insert(keepReasons, "Class quest")
        elseif q.hasEssentialStep or MatchesEssentialKeyword(q.name) then
          table.insert(keepReasons, "Essential / utility step")
        end
        if q.isEasyFreebie then
          table.insert(keepReasons, "Quick freebie XP (no combat / instant turn-in)")
        elseif q.isFreeOverlap then
          table.insert(keepReasons, "Zero-detour overlap")
        end
        if isOnQuest then
          table.insert(keepReasons, "Already in quest log")
        end
        if #keepReasons == 0 then
          if q.computedDetour and q.computedDetour > 0 then
            table.insert(keepReasons, string.format("On-route (~%dyd)", q.computedDetour))
          else
            table.insert(keepReasons, "Core route quest")
          end
        end
        reasonText = "Kept: " .. table.concat(keepReasons, " • ")
      end

      currentStepInfo = {
        qid = primaryQid,
        name = qName,
        questLevel = q and q.questLevel or SS.GetQuestLevel(primaryQid),
        isOrphan = (currentStepOrphan ~= nil),
        isSkipped = isSkipped,
        isRecommendedSkip = (cand ~= nil and not isSkipped),
        isEssential = isEssential,
        isOnQuest = isOnQuest,
        chainIds = chainIds,
        followNames = followNames,
        reasonText = reasonText,
      }
    end
  end

  return {
    guideName = guideName,
    guideGroup = guideGroup,
    curStep = curStep,
    totalSteps = totalSteps,
    level = level,
    xp = xp,
    xpMax = xpMax,
    rested = rested,
    restedFrac = restedFrac,
    restedPct = math.floor(restedFrac * 100 + 0.5),
    currentLevelFrac = currentLevelFrac,
    bracketStart = bracketStart,
    bracketEnd = bracketEnd,
    expectedNow = expectedNow,
    expectedEnd = expectedEnd,
    aheadNow = aheadNow,
    aheadProjected = aheadProjected,
    effectiveAhead = effectiveAhead,
    limitedByPeer = limitedByPeer,
    isAhead = (expectedNow ~= nil) and (effectiveAhead >= (tonumber(db.aheadThreshold) or 0.75)),
    isOutleveled = isOutleveled,
    expressActive = expressActive,
    nextGuideObj = nextBridge and nextBridge.nextGuide or nil,
    nextGuideName = nextBridge and nextBridge.nextName or nil,
    nextGuideGroup = nextBridge and nextBridge.nextGroup or nil,
    bridgeItems = bridgeItems,
    candidates = candidates,
    candidateByQid = candidateByQid,
    orphanSteps = orphanSteps,
    currentStepOrphan = currentStepOrphan,
    currentStepSkip = currentStepSkip,
    currentStepInfo = currentStepInfo,
    stepMeta = stepMeta,
    quests = quests,
    anchors = anchors,
  }
end
