local _, NS = ...
local SS = NS.SS

local UI = {}
SS.UI = UI

local FLAT_BG = {
  bgFile = "Interface\\Buttons\\WHITE8X8",
  edgeFile = "Interface\\Buttons\\WHITE8X8",
  tile = false,
  edgeSize = 1,
  insets = { left = 1, right = 1, top = 1, bottom = 1 },
}

local C = {
  bgBar      = { 0.07, 0.09, 0.13, 0.94 },
  bgDrawer   = { 0.06, 0.08, 0.11, 0.97 },
  bgCard     = { 0.10, 0.13, 0.18, 0.95 },
  bgHover    = { 0.15, 0.19, 0.27, 0.98 },
  border     = { 0.22, 0.28, 0.38, 1.00 },
  gold       = { 0.96, 0.78, 0.32, 1.00 },
  sky        = { 0.38, 0.78, 0.98, 1.00 },
  emerald    = { 0.30, 0.85, 0.52, 1.00 },
  amber      = { 0.98, 0.68, 0.24, 1.00 },
  muted      = { 0.62, 0.68, 0.77, 1.00 },
}

local barFrame, drawerFrame
local catText, catDivider
local statusDot, mainText, restedBadge, countBadge, quickSkipBtn, expandBtn
local drawerHeader, drawerCurve, outleveledCard, outleveledTitle, outleveledSub, outleveledExpressBtn, outleveledNextBtn
local currentCard, currentTitle, currentReason, currentSkipBtn, listBoxFrame, drawerContent, drawerEmpty
local drawerRows = {}
local btnAuto, btnThreshold, btnDetour, btnDock, btnReset

local function ApplyBox(frame, bg, border)
  if frame and frame.SetBackdrop then
    if not frame._ssBackdropSet then
      frame:SetBackdrop(FLAT_BG)
      frame._ssBackdropSet = true
    end
    frame:SetBackdropColor(bg[1], bg[2], bg[3], bg[4] or 1)
    frame:SetBackdropBorderColor(border[1], border[2], border[3], border[4] or 1)
  end
end

local function CreateMiniBtn(parent, width, height, text, accentBg, accentBorder, accentText)
  local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
  b:SetSize(width, height)
  b._bg = accentBg or { 0.13, 0.17, 0.24, 1 }
  b._hover = { math.min(1, b._bg[1] + 0.07), math.min(1, b._bg[2] + 0.08), math.min(1, b._bg[3] + 0.09), 1 }
  b._border = accentBorder or C.border
  b._text = accentText or { 0.92, 0.95, 0.99, 1 }
  ApplyBox(b, b._bg, b._border)

  b.label = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  b.label:SetPoint("CENTER", 0, 0)
  b.label:SetText(text or "")
  b.label:SetTextColor(b._text[1], b._text[2], b._text[3], 1)

  b:SetScript("OnEnter", function(self) ApplyBox(self, self._hover, self._border) end)
  b:SetScript("OnLeave", function(self) ApplyBox(self, self._bg, self._border) end)
  return b
end

local function IsDualBoxBarVisible()
  local dbb = _G.RXPDualBoxSyncBar
  return dbb and dbb.IsShown and dbb:IsShown() or false
end

local function ShouldShowCategoryStrip()
  local db = SS.db
  if not db or not db.showCategoryLine then return false end
  -- Avoid duplicating the Category line when RXP_DualBox_Forever's bar is docked right above us
  if db.docked and IsDualBoxBarVisible() then
    return false
  end
  return true
end

local function GetRXPAnchorFrame()
  local rxp = SS.GetRXPAddon()
  if rxp and rxp.v2 and type(rxp.v2.IsEnabled) == "function" and rxp.v2:IsEnabled() then
    if type(rxp.v2.GetGuideWindowAnchorFrame) == "function" then
      local v2f = rxp.v2:GetGuideWindowAnchorFrame()
      if v2f then return v2f, true, 0 end
    end
    if _G.RXPV2GuideWindow and _G.RXPV2GuideWindow.frame then
      return _G.RXPV2GuideWindow.frame, true, 0
    end
  end
  local legacy = _G.RXPFrame
  if not legacy then return nil, false, 0 end
  -- In RXP V1, if active steps are anchored BELOW RXPFrame, dock below CurrentStepFrame so we don't overlap them!
  local csf = legacy.CurrentStepFrame
  if csf and csf.anchor == "BOTTOM" and csf:IsShown() and (csf:GetHeight() or 0) > 4 then
    return csf, false, 0
  end
  -- Otherwise dock flush with V1's Footer/BottomFrame (which have 3px horizontal inset inside RXPFrame)
  if legacy.Footer and legacy.Footer:IsShown() then
    return legacy.Footer, false, 0
  end
  return legacy, false, 3
end

local ApplyPosition

local function EnsureAnchorHooked(anchor)
  if not anchor or anchor._rxpSsDockHooked or type(anchor.HookScript) ~= "function" then return end
  anchor._rxpSsDockHooked = true
  anchor:HookScript("OnShow", function()
    if SS.db and SS.db.enabled and barFrame then
      ApplyPosition()
      barFrame:Show()
    end
  end)
  anchor:HookScript("OnHide", function()
    if SS.db and SS.db.docked then
      if barFrame then barFrame:Hide() end
      if drawerFrame then drawerFrame:Hide() end
    end
  end)
end

ApplyPosition = function()
  if not barFrame then return end
  local db = SS.EnsureDB()
  local showCat = ShouldShowCategoryStrip()
  barFrame:SetHeight(showCat and 40 or 24)
  if catText then catText:SetShown(showCat) end
  if catDivider then catDivider:SetShown(showCat) end

  barFrame:ClearAllPoints()
  local rxpAnchor, isV2, hInset = GetRXPAnchorFrame()
  local rootRXP = isV2 and rxpAnchor or _G.RXPFrame
  EnsureAnchorHooked(rootRXP)
  EnsureAnchorHooked(rxpAnchor)

  if db.docked then
    if rxpAnchor and rxpAnchor:IsShown() and (not rootRXP or rootRXP:IsShown()) then
      local dualBar = IsDualBoxBarVisible() and _G.RXPDualBoxSyncBar or nil
      local anchor = dualBar or rxpAnchor
      local inset = dualBar and 0 or (hInset or 0)
      local targetScale = (rootRXP and rootRXP.GetScale and rootRXP:GetScale()) or 1
      if barFrame:GetScale() ~= targetScale then
        barFrame:SetScale(targetScale)
      end
      barFrame:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", inset, -3)
      barFrame:SetPoint("TOPRIGHT", anchor, "BOTTOMRIGHT", -inset, -3)
    else
      barFrame:Hide()
      if drawerFrame then drawerFrame:Hide() end
      return
    end
  else
    if barFrame:GetScale() ~= 1 then barFrame:SetScale(1) end
    barFrame:SetWidth(295)
    local p = db.pos or { point = "TOP", relativePoint = "TOP", x = 0, y = -160 }
    barFrame:SetPoint(p.point or "TOP", UIParent, p.relativePoint or "TOP", p.x or 0, p.y or -160)
  end

  if drawerFrame then
    drawerFrame:ClearAllPoints()
    local bottom = (barFrame:GetBottom() or 300) * (barFrame:GetEffectiveScale() or 1) / (UIParent:GetEffectiveScale() or 1)
    if bottom < 260 then
      drawerFrame:SetPoint("BOTTOMLEFT", barFrame, "TOPLEFT", 0, 4)
    else
      drawerFrame:SetPoint("TOPLEFT", barFrame, "BOTTOMLEFT", 0, -4)
    end
  end
end

UI.ApplyPosition = ApplyPosition

local function AcquireDrawerRow(idx)
  local row = drawerRows[idx]
  if row then return row end

  row = CreateFrame("Frame", nil, drawerContent, "BackdropTemplate")
  row:SetHeight(34)

  row.title = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  row.title:SetPoint("TOPLEFT", 8, -4)
  row.title:SetWidth(244)
  row.title:SetWordWrap(false)
  row.title:SetJustifyH("LEFT")

  row.sub = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  row.sub:SetPoint("BOTTOMLEFT", 8, 4)
  row.sub:SetWidth(244)
  row.sub:SetWordWrap(false)
  row.sub:SetJustifyH("LEFT")

  row.btn1 = CreateMiniBtn(row, 48, 20, "Skip", { 0.24, 0.18, 0.07, 1 }, C.gold, { 1, 0.88, 0.45, 1 })
  row.btn1:SetPoint("RIGHT", -56, 0)

  row.btn2 = CreateMiniBtn(row, 46, 20, "Keep", { 0.10, 0.14, 0.20, 1 }, C.border, { 0.78, 0.84, 0.92, 1 })
  row.btn2:SetPoint("RIGHT", -6, 0)

  drawerRows[idx] = row
  return row
end

local function RenderDrawer(snap)
  if not drawerFrame or not drawerContent then return end
  local db, charDB = SS.EnsureDB()

  if not db.drawerOpen or not snap or not barFrame:IsShown() then
    drawerFrame:Hide()
    return
  end

  local grp = (snap.guideGroup and snap.guideGroup ~= "") and snap.guideGroup or "(No category)"
  local gName = (snap.guideName and snap.guideName ~= "") and snap.guideName or "(No guide loaded)"
  drawerHeader:SetText(string.format("|cff7dd3fc%s|r  |cff64748b/|r  |cffffffff%s|r |cff94a3b8(Step %d/%d)|r",
    grp, gName, snap.curStep or 0, snap.totalSteps or 0))

  if snap.expectedNow then
    local signNow = (snap.aheadNow >= 0) and "+" or ""
    local signEff = (snap.effectiveAhead >= 0) and "+" or ""
    local col = snap.isAhead and "|cff4ade80" or (snap.effectiveAhead >= 0 and "|cff7dd3fc" or "|cfffbbf24")
    local peerNote = snap.limitedByPeer and " |cfffbbf24(partner-capped)|r" or ""
    drawerCurve:SetText(string.format("Lv %.2f vs exp %.2f (%s%.2f)  •  Rested |cff38bdf8%d%%|r  •  Eff %s%s%.2f Lv|r%s",
      snap.currentLevelFrac or snap.level, snap.expectedNow, signNow, snap.aheadNow,
      snap.restedPct or 0, col, signEff, snap.effectiveAhead or 0, peerNote))
  else
    drawerCurve:SetText(string.format("Lv %.2f  •  Rested |cff38bdf8%d%%|r  •  No level bracket detected in guide",
      snap.currentLevelFrac or snap.level, snap.restedPct or 0))
  end

  local topY = -42

  -- Outleveled / Next-Guide Bridge Card
  if snap.isOutleveled and snap.nextGuideName and outleveledCard then
    local bridge = snap.bridgeItems or {}
    local nBridge = #bridge
    outleveledCard:ClearAllPoints()
    outleveledCard:SetPoint("TOPLEFT", 8, topY)
    outleveledCard:SetPoint("TOPRIGHT", -8, topY)

    if nBridge == 0 then
      ApplyBox(outleveledCard, { 0.12, 0.08, 0.22, 0.96 }, { 0.72, 0.48, 0.98, 1 })
      outleveledTitle:SetText("|cffd8b4feOutleveled!|r Next: |cffffffff" .. tostring(snap.nextGuideName) .. "|r")
      outleveledSub:SetText("|cff4ade800 bridge quests/FPs left — safe to move on!|r")
    else
      ApplyBox(outleveledCard, { 0.14, 0.09, 0.20, 0.96 }, { 0.62, 0.42, 0.88, 1 })
      outleveledTitle:SetText("|cffd8b4feOutleveled!|r Next: |cffffffff" .. tostring(snap.nextGuideName) .. "|r")
      local names = {}
      for i = 1, math.min(2, nBridge) do
        table.insert(names, bridge[i].label)
      end
      local suffix = (nBridge > 2) and string.format(" (+%d)", nBridge - 2) or ""
      outleveledSub:SetText(string.format("|cffcbd5e1Bridge (%d): %s%s|r", nBridge, table.concat(names, ", "), suffix))
    end

    outleveledExpressBtn.label:SetText(db.expressMode and "|cff4ade80Express|r" or "Express")
    outleveledExpressBtn:SetScript("OnClick", function()
      SS.db.expressMode = not SS.db.expressMode
      SS.Engine.Refresh(SS.db.autoSkip)
    end)
    outleveledExpressBtn:SetScript("OnEnter", function(self)
      ApplyBox(self, self._hover, self._border)
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:AddLine("Outleveled Express Mode: " .. (SS.db.expressMode and "ON" or "OFF"), 0.82, 0.62, 1)
      GameTooltip:AddLine("When ON, marks all local-only quests in this guide as skip candidates — keeping ONLY flight paths, ready turn-ins, class/essential quests, and chains needed for " .. tostring(snap.nextGuideName) .. ".", 0.9, 0.9, 0.9, true)
      GameTooltip:Show()
    end)
    outleveledExpressBtn:SetScript("OnLeave", function(self)
      ApplyBox(self, self._bg, self._border)
      GameTooltip:Hide()
    end)

    outleveledNextBtn:SetScript("OnClick", function()
      SS.Engine.LoadNextGuide()
    end)
    outleveledNextBtn:SetScript("OnEnter", function(self)
      ApplyBox(self, self._hover, self._border)
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:AddLine("Jump to " .. tostring(snap.nextGuideName), 0.45, 0.85, 1)
      if nBridge == 0 then
        GameTooltip:AddLine("No remaining bridge quests or flight paths detected — safe to switch now!", 0.4, 1, 0.6, true)
      else
        GameTooltip:AddLine(string.format("%d remaining bridge item(s) in current guide:", nBridge), 1, 0.82, 0.3)
        for i = 1, math.min(6, nBridge) do
          GameTooltip:AddLine("  • " .. tostring(bridge[i].label), 0.9, 0.9, 0.9)
        end
        if nBridge > 6 then
          GameTooltip:AddLine("  ...and " .. tostring(nBridge - 6) .. " more", 0.65, 0.7, 0.8)
        end
      end
      GameTooltip:Show()
    end)
    outleveledNextBtn:SetScript("OnLeave", function(self)
      ApplyBox(self, self._bg, self._border)
      GameTooltip:Hide()
    end)

    outleveledCard:Show()
    topY = topY - 46
  elseif outleveledCard then
    outleveledCard:Hide()
  end

  -- Current Step Inspector Card ("Why kept?" + Force Skip / Skip Chain)
  local cInfo = snap.currentStepInfo
  if cInfo and currentCard then
    currentCard:ClearAllPoints()
    currentCard:SetPoint("TOPLEFT", 8, topY)
    currentCard:SetPoint("TOPRIGHT", -8, topY)
    local lvlStr = cInfo.questLevel and string.format(" |cff94a3b8(Lv %d)|r", cInfo.questLevel) or ""
    currentTitle:SetText("|cff7dd3fcCurrent:|r |cffffffff" .. tostring(cInfo.name) .. "|r" .. lvlStr)
    if cInfo.isOrphan then
      ApplyBox(currentCard, { 0.22, 0.07, 0.09, 0.96 }, { 0.94, 0.34, 0.38, 1 })
      currentReason:SetText("|cffff8a90" .. tostring(cInfo.reasonText) .. "|r")
    elseif cInfo.isRecommendedSkip then
      ApplyBox(currentCard, { 0.14, 0.12, 0.06, 0.96 }, C.gold)
      currentReason:SetText("|cfffde68a" .. tostring(cInfo.reasonText) .. "|r")
    elseif cInfo.isSkipped then
      ApplyBox(currentCard, { 0.08, 0.14, 0.10, 0.95 }, C.emerald)
      currentReason:SetText("|cff4ade80" .. tostring(cInfo.reasonText) .. "|r")
    else
      ApplyBox(currentCard, { 0.09, 0.12, 0.18, 0.96 }, { 0.24, 0.32, 0.46, 1 })
      currentReason:SetText("|cff94a3b8" .. tostring(cInfo.reasonText) .. "|r")
    end

    if cInfo.isSkipped then
      currentSkipBtn.label:SetText("Undo")
      currentSkipBtn:SetScript("OnClick", function()
        SS.Engine.UnskipQuest(cInfo.qid, false)
      end)
      currentSkipBtn:SetScript("OnEnter", function(self)
        ApplyBox(self, self._hover, self._border)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Restore this quest to the guide", 0.4, 1, 0.6)
        GameTooltip:Show()
      end)
    elseif cInfo.isOrphan then
      currentSkipBtn.label:SetText("Skip Missing")
      currentSkipBtn:SetScript("OnClick", function()
        SS.Engine.SkipQuestChain(cInfo.chainIds or { cInfo.qid }, cInfo.name, "not in quest log", true)
      end)
      currentSkipBtn:SetScript("OnEnter", function(self)
        ApplyBox(self, self._hover, self._border)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Skip Missing Quest (This Character Only)", 1, 0.48, 0.52)
        GameTooltip:AddLine("You don't have " .. tostring(cInfo.name) .. " in your quest log — skips this step & blocked follow-ups without affecting your party partner.", 0.9, 0.9, 0.9, true)
        GameTooltip:Show()
      end)
    elseif cInfo.chainIds and #cInfo.chainIds > 1 then
      currentSkipBtn.label:SetText("Skip Chain")
      currentSkipBtn:SetScript("OnClick", function()
        SS.Engine.SkipQuestChain(cInfo.chainIds, cInfo.name, "force-skipped chain")
      end)
      currentSkipBtn:SetScript("OnEnter", function(self)
        ApplyBox(self, self._hover, self._border)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Force-Skip Entire Chain", 1, 0.82, 0.3)
        GameTooltip:AddLine("Will skip:", 0.8, 0.8, 0.8)
        GameTooltip:AddLine("  • " .. tostring(cInfo.name), 1, 1, 1)
        for _, fn in ipairs(cInfo.followNames or {}) do
          GameTooltip:AddLine("  • " .. tostring(fn), 0.75, 0.88, 1)
        end
        if cInfo.isOnQuest then
          GameTooltip:AddLine(" ")
          GameTooltip:AddLine("Note: Already in quest log (abandon manually if desired).", 1, 0.65, 0.3, true)
        end
        GameTooltip:Show()
      end)
    else
      currentSkipBtn.label:SetText("Skip Anyway")
      currentSkipBtn:SetScript("OnClick", function()
        SS.Engine.SkipQuest(cInfo.qid, cInfo.name, "force-skipped", false)
      end)
      currentSkipBtn:SetScript("OnEnter", function(self)
        ApplyBox(self, self._hover, self._border)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Force-Skip Current Quest", 1, 0.82, 0.3)
        GameTooltip:AddLine("Skips remaining steps exclusively for " .. tostring(cInfo.name) .. ".", 0.85, 0.85, 0.85, true)
        GameTooltip:Show()
      end)
    end
    currentSkipBtn:SetScript("OnLeave", function(self)
      ApplyBox(self, self._bg, self._border)
      GameTooltip:Hide()
    end)

    currentCard:Show()
    topY = topY - 46
  elseif currentCard then
    currentCard:Hide()
  end

  listBoxFrame:ClearAllPoints()
  listBoxFrame:SetPoint("TOPLEFT", 8, topY)
  listBoxFrame:SetPoint("BOTTOMRIGHT", -8, 32)

  -- Update footer toggle labels
  btnAuto.label:SetText(db.autoSkip and "|cff4ade80Auto: ON|r" or "Auto: Off")
  btnThreshold.label:SetText(string.format("Ahead:+%.2f", tonumber(db.aheadThreshold) or 0.75))
  btnDetour.label:SetText(string.format("Detour:%dyd", tonumber(db.minDetourYards) or 240))
  btnDock.label:SetText(db.docked and "Docked" or "Free")

  local y = -4
  local rowIdx = 0

  -- 1. Active Skip Candidates (unskipped)
  local activeCands = {}
  for _, c in ipairs(snap.candidates or {}) do
    if not c.isSkipped then
      table.insert(activeCands, c)
    end
  end

  -- 2. Already Skipped Quests on this character
  local skippedList = {}
  for qid, info in pairs(charDB.skippedQuests or {}) do
    table.insert(skippedList, { qid = qid, info = info })
  end
  table.sort(skippedList, function(a, b) return (a.info.at or 0) > (b.info.at or 0) end)

  if #activeCands == 0 and #skippedList == 0 then
    for _, r in ipairs(drawerRows) do r:Hide() end
    if snap.isAhead then
      drawerEmpty:SetText("You're ahead of curve, and all upcoming quests are either chains, essentials, or zero-detour overlaps!")
    else
      drawerEmpty:SetText(string.format("No detour skips needed right now (Threshold: +%.2f Lv ahead).", tonumber(db.aheadThreshold) or 0.75))
    end
    drawerEmpty:Show()
    drawerContent:SetHeight(60)
    drawerFrame:Show()
    return
  end
  drawerEmpty:Hide()

  for _, cand in ipairs(activeCands) do
    rowIdx = rowIdx + 1
    local row = AcquireDrawerRow(rowIdx)
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", 2, y)
    row:SetPoint("TOPRIGHT", -2, y)
    ApplyBox(row, C.bgCard, C.border)

    local lvlStr = cand.questLevel and string.format(" |cff94a3b8(Lv %d)|r", cand.questLevel) or ""
    row.title:SetText(string.format("|cfffde68aStep %d|r  |cffffffff%s|r%s", cand.acceptStep or 0, cand.name or "Quest", lvlStr))
    row.sub:SetText("|cff7dd3fc" .. (cand.reasonText or "Standalone side quest") .. "|r")

    row.btn1:Show()
    row.btn1.label:SetText("Skip")
    row.btn1:SetScript("OnClick", function()
      if cand.chainIds and #cand.chainIds > 1 then
        SS.Engine.SkipQuestChain(cand.chainIds, cand.name, cand.reasonText)
      else
        SS.Engine.SkipQuest(cand.qid, cand.name, cand.reasonText, false)
      end
    end)

    row.btn2:Show()
    row.btn2.label:SetText("Keep")
    row.btn2:SetScript("OnClick", function()
      SS.Engine.KeepQuest(cand.qid)
    end)

    row:Show()
    y = y - 37
  end

  for _, sk in ipairs(skippedList) do
    rowIdx = rowIdx + 1
    local row = AcquireDrawerRow(rowIdx)
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", 2, y)
    row:SetPoint("TOPRIGHT", -2, y)
    ApplyBox(row, { 0.08, 0.14, 0.10, 0.92 }, { 0.18, 0.34, 0.24, 1 })

    row.title:SetText("|cff4ade80[Skipped]|r |cffcbd5e1" .. tostring(sk.info.name or ("Quest #" .. sk.qid)) .. "|r")
    row.sub:SetText("|cff64748b" .. tostring(sk.info.reason or "Skipped") .. "|r")

    row.btn1:Hide()
    row.btn2:Show()
    row.btn2.label:SetText("Undo")
    row.btn2:SetScript("OnClick", function()
      SS.Engine.UnskipQuest(sk.qid, false)
    end)

    row:Show()
    y = y - 37
  end

  for i = rowIdx + 1, #drawerRows do
    drawerRows[i]:Hide()
  end

  drawerContent:SetHeight(math.max(40, -y + 6))
  drawerFrame:Show()
end

function UI.Create()
  if barFrame then return end
  local db = SS.EnsureDB()

  barFrame = CreateFrame("Frame", "RXPSmartSkipBar", UIParent, "BackdropTemplate")
  barFrame:SetHeight(40)
  barFrame:SetWidth(295)
  barFrame:SetFrameStrata("MEDIUM")
  barFrame:SetClampedToScreen(true)
  barFrame:SetMovable(true)
  barFrame:EnableMouse(true)
  barFrame:RegisterForDrag("LeftButton")
  ApplyBox(barFrame, C.bgBar, C.border)

  barFrame:SetScript("OnDragStart", function(self)
    if not SS.db.docked then self:StartMoving() end
  end)
  barFrame:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local point, _, relPoint, x, y = self:GetPoint()
    SS.db.pos = { point = point, relativePoint = relPoint, x = math.floor(x + 0.5), y = math.floor(y + 0.5) }
  end)
  barFrame:SetScript("OnMouseUp", function(_, btn)
    if btn == "LeftButton" then
      SS.db.drawerOpen = not SS.db.drawerOpen
      UI.Update(SS.Engine.GetLastSnapshot())
    elseif btn == "RightButton" then
      SS.db.autoSkip = not SS.db.autoSkip
      SS.Print("Auto-Skip = " .. (SS.db.autoSkip and "|cff4ade80ON|r" or "|cfffbbf24OFF (Advisor)|r"))
      SS.Engine.Refresh(SS.db.autoSkip)
    end
  end)

  barFrame:SetScript("OnEnter", function(self)
    local snap = SS.Engine.GetLastSnapshot()
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:ClearLines()
    GameTooltip:AddDoubleLine("RXP SmartSkip", SS.db.autoSkip and "|cff4ade80Auto-Skip ON|r" or "|cff7dd3fcAdvisor Mode|r", 0.38, 0.78, 0.98, 1, 1, 1)
    if snap then
      if snap.guideGroup and snap.guideGroup ~= "" then
        GameTooltip:AddDoubleLine("Category:", snap.guideGroup, 0.75, 0.8, 0.9, 1, 0.88, 0.45)
      end
      if snap.guideName and snap.guideName ~= "" then
        GameTooltip:AddDoubleLine("Guide:", string.format("%s (Step %d/%d)", snap.guideName, snap.curStep or 0, snap.totalSteps or 0), 0.75, 0.8, 0.9, 1, 1, 1)
      end
      if snap.expectedNow then
        local curR = math.floor((snap.currentLevelFrac or 0) * 100 + 0.5) / 100
        local expR = math.floor((snap.expectedNow or 0) * 100 + 0.5) / 100
        local deltaR = curR - expR
        GameTooltip:AddDoubleLine("Level vs Guide:", string.format("Lv %.2f vs %.2f (%+.2f Lv)", curR, expR, deltaR), 0.75, 0.8, 0.9, 1, 1, 1)
      end
      GameTooltip:AddDoubleLine("Rested XP:", string.format("%d%% (+%.2f Lv projected)", snap.restedPct or 0, (snap.aheadProjected or 0) - (snap.aheadNow or 0)), 0.75, 0.8, 0.9, 0.35, 0.8, 1)
      local peer = SS.Engine.GetPeerCurve()
      if peer then
        GameTooltip:AddDoubleLine("Party Sync (" .. tostring(peer.name) .. "):", string.format("%+.2f Lv projected", peer.aheadProjected or 0), 0.75, 0.8, 0.9, 0.4, 1, 0.6)
      end
      if snap.isOutleveled and snap.nextGuideName then
        local bridge = snap.bridgeItems or {}
        GameTooltip:AddLine(" ")
        GameTooltip:AddDoubleLine("Outleveled Guide!", "Next: " .. tostring(snap.nextGuideName), 0.85, 0.65, 1, 0.45, 0.85, 1)
        if #bridge == 0 then
          GameTooltip:AddLine("  0 bridge quests/FPs remaining — safe to move on!", 0.4, 1, 0.6)
        else
          GameTooltip:AddLine(string.format("  %d bridge item(s) left before moving on%s:", #bridge, SS.db.expressMode and " (Express ON)" or ""), 0.9, 0.9, 0.95)
          for i = 1, math.min(4, #bridge) do
            GameTooltip:AddLine("    • " .. tostring(bridge[i].label), 0.78, 0.85, 0.95)
          end
          if #bridge > 4 then
            GameTooltip:AddLine("    ...and " .. tostring(#bridge - 4) .. " more", 0.62, 0.68, 0.77)
          end
        end
      end
      if snap.currentStepInfo then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Current Quest: " .. tostring(snap.currentStepInfo.name), 0.49, 0.83, 0.99)
        GameTooltip:AddLine("  " .. tostring(snap.currentStepInfo.reasonText), 0.9, 0.9, 0.9, true)
      end
      local totalOpt = 0
      local shown = 0
      for _, c in ipairs(snap.candidates or {}) do
        if not c.isSkipped then
          totalOpt = totalOpt + 1
          if shown < 4 then
            if shown == 0 then
              GameTooltip:AddLine(" ")
              GameTooltip:AddLine("Upcoming Skip Candidates:", 1, 0.82, 0.3)
            end
            GameTooltip:AddDoubleLine("  " .. tostring(c.name), c.reasonText or "", 1, 1, 1, 0.6, 0.85, 1)
            shown = shown + 1
          end
        end
      end
      if totalOpt > shown then
        GameTooltip:AddLine(string.format("  ...and %d more (click bar to open drawer)", totalOpt - shown), 0.62, 0.68, 0.77)
      end
    end
    GameTooltip:AddLine(" ")
    if SS.db.highlightCards then
      GameTooltip:AddLine("Cards: |cff8b95c9Navy|r Core • |cff38d9e8Teal|r Along way • |cfffbbf24Amber|r Skip • |cffff6b72Red|r Missing • |cff4ade80Green|r Skipped", 0.72, 0.78, 0.88)
    end
    GameTooltip:AddLine("Left-click: Open Skip Drawer  |  Right-click: Toggle Auto-Skip", 0.55, 0.75, 0.95)
    GameTooltip:Show()
  end)
  barFrame:SetScript("OnLeave", function() GameTooltip:Hide() end)

  -- Top strip: Guide Category (shown when solo / not duplicated by DualBox bar)
  catText = barFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  catText:SetPoint("TOPLEFT", 7, -3)
  catText:SetPoint("TOPRIGHT", -7, -3)
  catText:SetJustifyH("LEFT")
  catText:SetWordWrap(false)

  catDivider = barFrame:CreateTexture(nil, "ARTWORK")
  catDivider:SetHeight(1)
  catDivider:SetPoint("TOPLEFT", 4, -17)
  catDivider:SetPoint("TOPRIGHT", -4, -17)
  catDivider:SetColorTexture(0.24, 0.30, 0.40, 0.65)

  -- Bottom main row
  statusDot = barFrame:CreateTexture(nil, "OVERLAY")
  statusDot:SetSize(8, 8)
  statusDot:SetPoint("BOTTOMLEFT", 7, 7)
  statusDot:SetColorTexture(0.5, 0.55, 0.65, 1)

  expandBtn = barFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  expandBtn:SetPoint("BOTTOMRIGHT", -6, 6)
  expandBtn:SetText("v")
  expandBtn:SetTextColor(C.muted[1], C.muted[2], C.muted[3], 1)

  quickSkipBtn = CreateMiniBtn(barFrame, 56, 17, "Skip ->", { 0.28, 0.20, 0.06, 1 }, C.gold, { 1, 0.9, 0.45, 1 })
  quickSkipBtn:SetPoint("RIGHT", expandBtn, "LEFT", -6, 0)
  quickSkipBtn:Hide()

  countBadge = barFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  countBadge:SetPoint("RIGHT", expandBtn, "LEFT", -6, 0)

  restedBadge = barFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  restedBadge:SetPoint("RIGHT", countBadge, "LEFT", -6, 0)

  mainText = barFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  mainText:SetPoint("LEFT", statusDot, "RIGHT", 6, 0)
  mainText:SetPoint("RIGHT", restedBadge, "LEFT", -6, 0)
  mainText:SetJustifyH("LEFT")
  mainText:SetWordWrap(false)

  -- Expandable Advisor Drawer
  drawerFrame = CreateFrame("Frame", "RXPSmartSkipDrawer", UIParent, "BackdropTemplate")
  drawerFrame:SetSize(392, 354)
  drawerFrame:SetFrameStrata("DIALOG")
  drawerFrame:SetClampedToScreen(true)
  drawerFrame:EnableMouse(true)
  ApplyBox(drawerFrame, C.bgDrawer, { 0.28, 0.36, 0.48, 1 })
  drawerFrame:Hide()

  drawerHeader = drawerFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  drawerHeader:SetPoint("TOPLEFT", 10, -8)
  drawerHeader:SetPoint("TOPRIGHT", -10, -8)
  drawerHeader:SetJustifyH("LEFT")
  drawerHeader:SetWordWrap(false)

  drawerCurve = drawerFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  drawerCurve:SetPoint("TOPLEFT", 10, -24)
  drawerCurve:SetPoint("TOPRIGHT", -10, -24)
  drawerCurve:SetJustifyH("LEFT")
  drawerCurve:SetWordWrap(false)
  drawerCurve:SetTextColor(C.muted[1], C.muted[2], C.muted[3], 1)

  -- Outleveled / Next-Guide Bridge Card
  outleveledCard = CreateFrame("Frame", nil, drawerFrame, "BackdropTemplate")
  outleveledCard:SetPoint("TOPLEFT", 8, -42)
  outleveledCard:SetPoint("TOPRIGHT", -8, -42)
  outleveledCard:SetHeight(40)
  ApplyBox(outleveledCard, { 0.14, 0.09, 0.20, 0.96 }, { 0.62, 0.42, 0.88, 1 })
  outleveledCard:Hide()

  outleveledTitle = outleveledCard:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  outleveledTitle:SetPoint("TOPLEFT", 8, -5)
  outleveledTitle:SetWidth(230)
  outleveledTitle:SetWordWrap(false)
  outleveledTitle:SetJustifyH("LEFT")

  outleveledSub = outleveledCard:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  outleveledSub:SetPoint("BOTTOMLEFT", 8, 5)
  outleveledSub:SetWidth(230)
  outleveledSub:SetWordWrap(false)
  outleveledSub:SetJustifyH("LEFT")

  outleveledNextBtn = CreateMiniBtn(outleveledCard, 56, 22, "Next ->", { 0.14, 0.22, 0.34, 1 }, C.sky, { 0.72, 0.92, 1, 1 })
  outleveledNextBtn:SetPoint("RIGHT", -6, 0)

  outleveledExpressBtn = CreateMiniBtn(outleveledCard, 62, 22, "Express", { 0.22, 0.12, 0.32, 1 }, { 0.72, 0.48, 0.98, 1 }, { 0.92, 0.80, 1, 1 })
  outleveledExpressBtn:SetPoint("RIGHT", outleveledNextBtn, "LEFT", -4, 0)

  -- Current Quest Inspector Card
  currentCard = CreateFrame("Frame", nil, drawerFrame, "BackdropTemplate")
  currentCard:SetPoint("TOPLEFT", 8, -42)
  currentCard:SetPoint("TOPRIGHT", -8, -42)
  currentCard:SetHeight(40)
  ApplyBox(currentCard, C.bgCard, C.border)
  currentCard:Hide()

  currentTitle = currentCard:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  currentTitle:SetPoint("TOPLEFT", 8, -5)
  currentTitle:SetWidth(276)
  currentTitle:SetWordWrap(false)
  currentTitle:SetJustifyH("LEFT")

  currentReason = currentCard:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  currentReason:SetPoint("BOTTOMLEFT", 8, 5)
  currentReason:SetWidth(276)
  currentReason:SetWordWrap(false)
  currentReason:SetJustifyH("LEFT")

  currentSkipBtn = CreateMiniBtn(currentCard, 80, 22, "Skip Anyway", { 0.24, 0.16, 0.06, 1 }, C.gold, { 1, 0.88, 0.45, 1 })
  currentSkipBtn:SetPoint("RIGHT", -6, 0)

  listBoxFrame = CreateFrame("Frame", nil, drawerFrame, "BackdropTemplate")
  listBoxFrame:SetPoint("TOPLEFT", 8, -88)
  listBoxFrame:SetPoint("BOTTOMRIGHT", -8, 54)
  ApplyBox(listBoxFrame, { 0.04, 0.05, 0.08, 0.94 }, C.border)

  local scroll = CreateFrame("ScrollFrame", nil, listBoxFrame, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 4, -4)
  scroll:SetPoint("BOTTOMRIGHT", -24, 4)

  drawerContent = CreateFrame("Frame", nil, scroll)
  drawerContent:SetWidth(342)
  drawerContent:SetHeight(1)
  scroll:SetScrollChild(drawerContent)

  drawerEmpty = listBoxFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  drawerEmpty:SetPoint("CENTER", 0, 0)
  drawerEmpty:SetWidth(310)
  drawerEmpty:SetJustifyH("CENTER")
  drawerEmpty:SetTextColor(C.muted[1], C.muted[2], C.muted[3], 1)

  -- Visual Card Color Legend strip above footer buttons
  local legendRow = CreateFrame("Frame", nil, drawerFrame, "BackdropTemplate")
  legendRow:SetPoint("BOTTOMLEFT", 8, 30)
  legendRow:SetPoint("BOTTOMRIGHT", -8, 30)
  legendRow:SetHeight(20)
  ApplyBox(legendRow, { 0.05, 0.07, 0.11, 0.92 }, { 0.18, 0.23, 0.32, 0.9 })

  local LEGEND_ITEMS = {
    { label = "Core",      bg = { 0.10, 0.11, 0.22, 1 }, bd = { 0.55, 0.62, 0.85, 1 }, desc = "Core route / quest chain — do normally." },
    { label = "Along Way", bg = { 0.06, 0.28, 0.30, 1 }, bd = { 0.26, 0.92, 0.95, 1 }, desc = "Overlaps your route — finish if convenient, don't detour for it." },
    { label = "Skip?",     bg = { 0.28, 0.19, 0.04, 1 }, bd = { 1.00, 0.78, 0.22, 1 }, desc = "Skip candidate when ahead — click Skip -> on the bar (or toggle Auto-Skip)." },
    { label = "Missing",   bg = { 0.25, 0.07, 0.09, 1 }, bd = { 0.95, 0.34, 0.38, 1 }, desc = "Quest missing from log (or prerequisite missing) — safe to skip." },
    { label = "Skipped",   bg = { 0.07, 0.18, 0.12, 1 }, bd = { 0.28, 0.76, 0.46, 1 }, desc = "Marked skipped by SmartSkip (auto-advances past it)." },
  }
  local lx = 6
  for _, item in ipairs(LEGEND_ITEMS) do
    local entry = CreateFrame("Frame", nil, legendRow)
    entry:SetHeight(16)
    entry:SetPoint("LEFT", lx, 0)
    entry:EnableMouse(true)

    local sw = CreateFrame("Frame", nil, entry, "BackdropTemplate")
    sw:SetSize(10, 10)
    sw:SetPoint("LEFT", 0, 0)
    ApplyBox(sw, item.bg, item.bd)

    local lbl = entry:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    lbl:SetPoint("LEFT", sw, "RIGHT", 4, 0)
    lbl:SetText(item.label)
    lbl:SetTextColor(item.bd[1], item.bd[2], item.bd[3], 1)

    local ew = math.ceil((lbl:GetStringWidth() or 36) + 16)
    entry:SetWidth(ew)
    lx = lx + ew + 8

    entry:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      GameTooltip:ClearLines()
      GameTooltip:AddLine("Card Color: " .. item.label, item.bd[1], item.bd[2], item.bd[3])
      GameTooltip:AddLine(item.desc, 0.9, 0.9, 0.9, true)
      GameTooltip:Show()
    end)
    entry:SetScript("OnLeave", function() GameTooltip:Hide() end)
  end

  -- Footer Controls
  btnAuto = CreateMiniBtn(drawerFrame, 70, 20, "Auto: Off")
  btnAuto:SetPoint("BOTTOMLEFT", 8, 6)
  btnAuto:SetScript("OnClick", function()
    SS.db.autoSkip = not SS.db.autoSkip
    SS.Engine.Refresh(SS.db.autoSkip)
  end)
  btnAuto:SetScript("OnEnter", function(self)
    ApplyBox(self, self._hover, self._border)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine(SS.db.autoSkip and "Auto-Skip: ON" or "Mode: Advisor (Manual)", 0.38, 0.78, 0.98)
    GameTooltip:AddLine(SS.db.autoSkip
      and "Automatically skips recommended detour/optional quests when ahead."
      or "Keeps quests by default and highlights skip candidates so you decide. Click to enable Auto-Skip.", 0.9, 0.9, 0.9, true)
    GameTooltip:Show()
  end)
  btnAuto:SetScript("OnLeave", function(self)
    ApplyBox(self, self._bg, self._border)
    GameTooltip:Hide()
  end)

  local THRESHOLDS = { 0.50, 0.75, 1.00, 1.50 }
  btnThreshold = CreateMiniBtn(drawerFrame, 84, 20, "Ahead:+0.75")
  btnThreshold:SetPoint("LEFT", btnAuto, "RIGHT", 4, 0)
  btnThreshold:SetScript("OnClick", function()
    local cur = tonumber(SS.db.aheadThreshold) or 0.75
    local nextVal = THRESHOLDS[1]
    for i, v in ipairs(THRESHOLDS) do
      if math.abs(v - cur) < 0.05 then
        nextVal = THRESHOLDS[(i % #THRESHOLDS) + 1]
        break
      end
    end
    SS.db.aheadThreshold = nextVal
    SS.Engine.Refresh(SS.db.autoSkip)
  end)

  local DETOURS = { 160, 240, 320, 400 }
  btnDetour = CreateMiniBtn(drawerFrame, 84, 20, "Detour:240yd")
  btnDetour:SetPoint("LEFT", btnThreshold, "RIGHT", 4, 0)
  btnDetour:SetScript("OnClick", function()
    local cur = tonumber(SS.db.minDetourYards) or 240
    local nextVal = DETOURS[1]
    for i, v in ipairs(DETOURS) do
      if v == cur then
        nextVal = DETOURS[(i % #DETOURS) + 1]
        break
      end
    end
    SS.db.minDetourYards = nextVal
    SS.Engine.Refresh(false)
  end)

  btnDock = CreateMiniBtn(drawerFrame, 60, 20, "Docked")
  btnDock:SetPoint("LEFT", btnDetour, "RIGHT", 4, 0)
  btnDock:SetScript("OnClick", function()
    SS.db.docked = not SS.db.docked
    UI.Update(SS.Engine.GetLastSnapshot())
  end)

  btnReset = CreateMiniBtn(drawerFrame, 52, 20, "Reset")
  btnReset:SetPoint("LEFT", btnDock, "RIGHT", 4, 0)
  btnReset:SetScript("OnClick", function()
    SS.Engine.ResetCharacterSkips()
  end)

  EnsureAnchorHooked(GetRXPAnchorFrame())

  if not db.enabled then barFrame:Hide() end
end

-- ============================================================================
-- RXP Step Card Tinting (Active Sticky/Current Cards + Guide Step List Cards)
-- ============================================================================

local CARD_STYLES = {
  skip_ahead = {
    bg = { 0.28, 0.19, 0.04, 0.95 },
    border = { 1.00, 0.78, 0.22, 1.00 },
    title = { 1.00, 0.88, 0.42, 1.00 },
    badge = "SKIP?",
    badgeBg = { 0.34, 0.22, 0.04, 0.96 },
    tipTitle = "Skip Candidate",
    tipDesc = "You're ahead of the guide — safe to skip to save time.",
  },
  skip_opt = {
    bg = { 0.19, 0.15, 0.08, 0.95 },
    border = { 0.74, 0.58, 0.26, 0.95 },
    title = { 0.96, 0.80, 0.42, 1.00 },
    badge = "OPTIONAL",
    badgeBg = { 0.24, 0.18, 0.07, 0.96 },
    tipTitle = "Optional Side Quest",
    tipDesc = "Safe to skip once you're ahead of the guide curve.",
  },
  along_way = {
    bg = { 0.06, 0.28, 0.30, 0.95 },
    border = { 0.26, 0.92, 0.95, 1.00 },
    title = { 0.55, 0.98, 1.00, 1.00 },
    badge = "ALONG WAY",
    badgeBg = { 0.05, 0.30, 0.34, 0.96 },
    tipTitle = "Along the Way (Bonus)",
    tipDesc = "Overlaps your route — finish if convenient, don't go out of your way.",
  },
  orphan = {
    bg = { 0.25, 0.07, 0.09, 0.95 },
    border = { 0.95, 0.34, 0.38, 1.00 },
    title = { 1.00, 0.58, 0.60, 1.00 },
    badge = "MISSING",
    badgeBg = { 0.32, 0.07, 0.09, 0.96 },
    tipTitle = "Missing Quest",
    tipDesc = "Quest is not in your log (or prerequisite missing) — safe to skip.",
  },
  skipped = {
    bg = { 0.07, 0.18, 0.12, 0.94 },
    border = { 0.28, 0.76, 0.46, 0.95 },
    title = { 0.35, 0.92, 0.56, 1.00 },
    badge = "SKIPPED",
    badgeBg = { 0.06, 0.24, 0.13, 0.96 },
    tipTitle = "Skipped",
    tipDesc = "Marked skipped by SmartSkip (auto-advances past this step).",
  },
}

local function BuildCardBadgeDetail(snap, stepIdx, state)
  if not snap or not stepIdx then return nil end
  if state == "orphan" and snap.orphanSteps and snap.orphanSteps[stepIdx] then
    local o = snap.orphanSteps[stepIdx]
    return string.format("%s — %s", tostring(o.name or "Quest"), tostring(o.reasonText or "not in quest log"))
  end
  local sm = snap.stepMeta and snap.stepMeta[stepIdx]
  if sm and type(sm.qids) == "table" then
    for _, qid in ipairs(sm.qids) do
      if (state == "skip_ahead" or state == "skip_opt") and snap.candidateByQid and snap.candidateByQid[qid] then
        local c = snap.candidateByQid[qid]
        return string.format("%s — %s", tostring(c.name or "Quest"), tostring(c.reasonText or "optional detour"))
      end
      if state == "skipped" and SS.charDB and SS.charDB.skippedQuests and SS.charDB.skippedQuests[qid] then
        local sk = SS.charDB.skippedQuests[qid]
        return string.format("%s (%s)", tostring(sk.name or "Quest"), tostring(sk.reason or "skipped"))
      end
      if state == "along_way" and snap.quests and snap.quests[qid] then
        local q = snap.quests[qid]
        if q.isAlmostDone and q.progress then
          return string.format("%s — Almost done (%d/%d)", tostring(q.name), q.progress.fulfilled, q.progress.required)
        end
        return tostring(q.name) .. " — overlaps your main route"
      end
    end
  end
  return nil
end

local function UpdateCardBadge(parentFrame, state, style, detail, xOff, yOff)
  if not parentFrame then return end
  local badge = parentFrame._ssBadge
  if not style or not style.badge then
    if badge then
      badge._state = nil
      if badge:IsShown() then badge:Hide() end
    end
    return
  end
  if not badge then
    badge = CreateFrame("Frame", nil, parentFrame, "BackdropTemplate")
    badge:SetHeight(13)
    badge:EnableMouse(true)
    badge.lbl = badge:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    badge.lbl:SetPoint("CENTER", 0, 0)
    local fontFile, _, fontFlags = badge.lbl:GetFont()
    if fontFile then
      badge.lbl:SetFont(fontFile, 9, fontFlags or "OUTLINE")
    end
    badge:SetScript("OnEnter", function(self)
      local st = self._style
      if not st then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:ClearLines()
      GameTooltip:AddLine("RXP SmartSkip: " .. tostring(st.tipTitle or st.badge), st.title[1], st.title[2], st.title[3])
      if self._detail and self._detail ~= "" then
        GameTooltip:AddLine(self._detail, 1, 1, 1, true)
      end
      if st.tipDesc then
        GameTooltip:AddLine(st.tipDesc, 0.78, 0.84, 0.92, true)
      end
      if self._state == "skip_ahead" or self._state == "skip_opt" or self._state == "orphan" then
        GameTooltip:AddLine(SS.db and SS.db.autoSkip
          and "Auto-Skip is ON (will skip automatically)."
          or "Advisor Mode: click Skip -> on the SmartSkip bar to skip, or right-click the bar for Auto-Skip.", 0.55, 0.75, 0.95, true)
      end
      GameTooltip:Show()
    end)
    badge:SetScript("OnLeave", function() GameTooltip:Hide() end)
    parentFrame._ssBadge = badge
  end
  badge._detail = detail
  local targetX = xOff or -4
  local targetY = yOff or -3
  if badge._state == state and badge._xOff == targetX and badge._yOff == targetY and badge:IsShown() then
    return
  end
  badge._state = state
  badge._style = style
  badge._xOff = targetX
  badge._yOff = targetY
  ApplyBox(badge, style.badgeBg or style.bg, style.border)
  badge.lbl:SetText(style.badge)
  badge.lbl:SetTextColor(style.title[1], style.title[2], style.title[3], 1)
  badge:SetWidth(math.ceil((badge.lbl:GetStringWidth() or 34) + 8))
  badge:ClearAllPoints()
  badge:SetPoint("TOPRIGHT", parentFrame, "TOPRIGHT", targetX, targetY)
  badge:SetFrameLevel((parentFrame:GetFrameLevel() or 1) + 4)
  badge:Show()
end

local function SetTexGroupColor(group, col)
  if not group or type(group.textures) ~= "table" or not col then return end
  local r, g, b, a = col[1] or 1, col[2] or 1, col[3] or 1, col[4] or 1
  for _, tex in ipairs(group.textures) do
    if tex and tex.SetVertexColor then
      tex:SetVertexColor(r, g, b, a)
    end
  end
end

local function ClassifyCardState(snap, stepIdx, elementRows, db, charDB)
  if not db or not charDB then
    db, charDB = SS.EnsureDB()
  end
  if not db.enabled or not db.highlightCards or not snap then
    return nil
  end

  local qids = nil
  local sm = stepIdx and snap.stepMeta and snap.stepMeta[stepIdx] or nil
  if sm then
    if sm.hasEssential then return nil end
    qids = sm.qids
  end

  if (not qids or #qids == 0) and type(elementRows) == "table" then
    local seen = {}
    qids = {}
    for _, row in ipairs(elementRows) do
      local el = row and row.element
      local qid = el and el.questId and math.abs(tonumber(el.questId) or 0) or 0
      if qid > 0 and not seen[qid] then
        seen[qid] = true
        table.insert(qids, qid)
      end
    end
  end

  if not qids or #qids == 0 then return nil end

  local skippedCount = 0
  local candidateCount = 0
  local alongWayCount = 0
  local coreCount = 0
  local hasEssentialQuest = false
  local hasReadyTurnin = false

  for _, qid in ipairs(qids) do
    local q = snap.quests and snap.quests[qid] or nil
    if q and q.isEssential then hasEssentialQuest = true end
    if q and q.readyToTurnIn then hasReadyTurnin = true end

    if charDB.skippedQuests[qid] then
      skippedCount = skippedCount + 1
    elseif snap.candidateByQid and snap.candidateByQid[qid] then
      candidateCount = candidateCount + 1
    elseif q and (q.isAlongWayBonus or (q.isAlmostDone and not q.isEssential)) and not (sm and sm.hasTurnin) then
      alongWayCount = alongWayCount + 1
    else
      coreCount = coreCount + 1
    end
  end

  if skippedCount == #qids then
    return "skipped"
  elseif stepIdx and snap.orphanSteps and snap.orphanSteps[stepIdx] then
    return "orphan"
  elseif candidateCount > 0 and coreCount == 0 and alongWayCount == 0 then
    return snap.isAhead and "skip_ahead" or "skip_opt"
  elseif not (sm and sm.hasTurnin) and not hasEssentialQuest and not hasReadyTurnin then
    if sm and sm.isPassiveAlongWay then
      return "along_way"
    elseif sm and (sm.sticky or sm.completewith) and (alongWayCount + candidateCount) > 0 and coreCount == 0 then
      return "along_way"
    end
  end
  return nil
end

function UI.ApplyCardHighlights(snap)
  local rxp = SS.GetRXPAddon()
  if not rxp then return end
  local db, charDB = SS.EnsureDB()

  local v2 = rxp.v2
  local useV2 = v2 and type(v2.IsEnabled) == "function" and v2:IsEnabled()

  if useV2 then
    local theme = type(v2.GetTheme) == "function" and v2:GetTheme() or nil
    local defaultBg = theme and theme.backgroundColors and theme.backgroundColors.common or { 0.10, 0.11, 0.19, 0.95 }
    local defaultBorder = theme and theme.borderColors and theme.borderColors.commonEdge or { 0.72, 0.75, 0.84, 1.0 }
    local defaultTitle = theme and theme.textColor and theme.textColor.title or { 0.09, 0.82, 1.0, 1.0 }

    -- 1. Active step cards (sticky cards + current step card above guide window)
    local pName = rxp.player and rxp.player.name or (type(UnitName) == "function" and UnitName("player"))
    local pState = pName and v2.state and v2.state.player and v2.state.player[pName]
    local activeItems = pState and pState.activeStepItems
    if type(activeItems) == "table" then
      for _, stepItem in ipairs(activeItems) do
        if type(stepItem) == "table" and stepItem.card then
          local stepIdx = stepItem.rxpRenderIndex
          if not stepIdx and type(stepItem.elementRows) == "table" and stepItem.elementRows[1] and stepItem.elementRows[1].step then
            stepIdx = stepItem.elementRows[1].step.index
          end
          local state = ClassifyCardState(snap, stepIdx, stepItem.elementRows, db, charDB)
          local style = state and CARD_STYLES[state] or nil
          if style then
            SetTexGroupColor(stepItem.card.rxpBackground, style.bg)
            SetTexGroupColor(stepItem.card.rxpBorder, style.border)
            if stepItem.title then
              SetTexGroupColor(stepItem.title.rxpBackground, style.bg)
              SetTexGroupColor(stepItem.title.rxpBorder, style.border)
            end
            if stepItem.titletext then
              stepItem.titletext:SetTextColor(style.title[1], style.title[2], style.title[3], style.title[4])
            end
            UpdateCardBadge(stepItem.card, state, style, BuildCardBadgeDetail(snap, stepIdx, state), -5, -4)
            stepItem._ssTinted = true
          elseif stepItem._ssTinted then
            SetTexGroupColor(stepItem.card.rxpBackground, defaultBg)
            SetTexGroupColor(stepItem.card.rxpBorder, defaultBorder)
            if stepItem.title then
              SetTexGroupColor(stepItem.title.rxpBackground, defaultBg)
              SetTexGroupColor(stepItem.title.rxpBorder, defaultBorder)
            end
            if stepItem.titletext then
              stepItem.titletext:SetTextColor(defaultTitle[1], defaultTitle[2], defaultTitle[3], defaultTitle[4] or 1)
            end
            UpdateCardBadge(stepItem.card, nil, nil, nil)
            stepItem._ssTinted = nil
          else
            UpdateCardBadge(stepItem.card, nil, nil, nil)
          end
        end
      end
    end

    -- 2. Scrollable Guide Step list cards inside the main RXP window
    local gw = type(v2.GetGuideWindow) == "function" and v2:GetGuideWindow() or nil
    local listItems = gw and gw.guideSteps and gw.guideSteps.items
    if type(listItems) == "table" then
      for _, item in pairs(listItems) do
        if type(item) == "table" and item.frame then
          local stepIdx = item.index or (item.row and item.row.index)
          local state = ClassifyCardState(snap, stepIdx, nil, db, charDB)
          local style = state and CARD_STYLES[state] or nil
          if style then
            SetTexGroupColor(item.frame.rxpBackground, style.bg)
            SetTexGroupColor(item.frame.rxpBorder, style.border)
            UpdateCardBadge(item.frame, state, style, BuildCardBadgeDetail(snap, stepIdx, state), -4, -3)
            item._ssTinted = true
          elseif item._ssTinted then
            SetTexGroupColor(item.frame.rxpBackground, defaultBg)
            SetTexGroupColor(item.frame.rxpBorder, defaultBorder)
            UpdateCardBadge(item.frame, nil, nil, nil)
            item._ssTinted = nil
          else
            UpdateCardBadge(item.frame, nil, nil, nil)
          end
        end
      end
    end
  else
    -- Classic RXP V1 support: active/sticky step cards + scrollable step list cards!
    local rxpFrame = rxp.RXPFrame
    local defBg = (rxp.colors and rxp.colors.background) or { 0.08, 0.08, 0.14, 0.9 }
    local defListBg = (rxp.colors and rxp.colors.bottomFrameBG) or { 0.07, 0.07, 0.12, 0.85 }
    local defTitle = (rxp.activeTheme and rxp.activeTheme.textColor) or { 1, 1, 1, 1 }

    local pool = rxpFrame and rxpFrame.CurrentStepFrame and rxpFrame.CurrentStepFrame.framePool
    if type(pool) == "table" then
      for _, sf in ipairs(pool) do
        if sf and sf.SetBackdropColor then
          local stepIdx = (sf.step and sf.step.index) or sf.index
          local state = ClassifyCardState(snap, stepIdx, nil, db, charDB)
          local style = state and CARD_STYLES[state] or nil
          if style then
            sf:SetBackdropColor(style.bg[1], style.bg[2], style.bg[3], style.bg[4])
            if sf.SetBackdropBorderColor then
              sf:SetBackdropBorderColor(style.border[1], style.border[2], style.border[3], style.border[4])
            end
            if sf.number and sf.number.SetBackdropColor then
              sf.number:SetBackdropColor(style.bg[1], style.bg[2], style.bg[3], style.bg[4])
              if sf.number.SetBackdropBorderColor then
                sf.number:SetBackdropBorderColor(style.border[1], style.border[2], style.border[3], style.border[4])
              end
              if sf.number.text then
                sf.number.text:SetTextColor(style.title[1], style.title[2], style.title[3], style.title[4])
              end
            end
            UpdateCardBadge(sf, state, style, BuildCardBadgeDetail(snap, stepIdx, state), -4, -3)
            sf._ssTinted = true
          elseif sf._ssTinted then
            sf:SetBackdropColor(defBg[1], defBg[2], defBg[3], defBg[4] or 0.9)
            if sf.SetBackdropBorderColor then
              sf:SetBackdropBorderColor(1, 1, 1, 1)
            end
            if sf.number and sf.number.SetBackdropColor then
              sf.number:SetBackdropColor(defBg[1], defBg[2], defBg[3], defBg[4] or 0.9)
              if sf.number.SetBackdropBorderColor then
                sf.number:SetBackdropBorderColor(1, 1, 1, 1)
              end
              if sf.number.text then
                sf.number.text:SetTextColor(defTitle[1], defTitle[2], defTitle[3], defTitle[4] or 1)
              end
            end
            UpdateCardBadge(sf, nil, nil, nil)
            sf._ssTinted = nil
          else
            UpdateCardBadge(sf, nil, nil, nil)
          end
        end
      end
    end

    local scrollPool = rxpFrame and rxpFrame.ScrollChild and rxpFrame.ScrollChild.framePool
    if type(scrollPool) == "table" then
      for _, lf in ipairs(scrollPool) do
        if lf and lf.SetBackdropColor and (lf:IsShown() or lf._ssTinted) then
          local stepIdx = (lf.step and lf.step.index) or lf.index
          local state = ClassifyCardState(snap, stepIdx, nil, db, charDB)
          local style = state and CARD_STYLES[state] or nil
          if style then
            lf._ssStyle = style
            lf:SetBackdropColor(style.bg[1], style.bg[2], style.bg[3], style.bg[4])
            UpdateCardBadge(lf, state, style, BuildCardBadgeDetail(snap, stepIdx, state), -3, -2)
            lf._ssTinted = true
            if not lf._ssLeaveHooked and type(lf.HookScript) == "function" then
              lf._ssLeaveHooked = true
              lf:HookScript("OnLeave", function(self)
                if self._ssStyle then
                  local st = self._ssStyle
                  self:SetBackdropColor(st.bg[1], st.bg[2], st.bg[3], st.bg[4])
                end
              end)
            end
          elseif lf._ssTinted then
            lf._ssStyle = nil
            lf:SetBackdropColor(defListBg[1], defListBg[2], defListBg[3], defListBg[4] or 0.85)
            UpdateCardBadge(lf, nil, nil, nil)
            lf._ssTinted = nil
          else
            UpdateCardBadge(lf, nil, nil, nil)
          end
        end
      end
    end
  end
end

function UI.Update(snap)
  if not barFrame then UI.Create() end
  local db = SS.EnsureDB()
  if not db.enabled or not snap then
    barFrame:Hide()
    if drawerFrame then drawerFrame:Hide() end
    UI.ApplyCardHighlights(nil)
    return
  end

  ApplyPosition()
  local rxpAnchor = GetRXPAnchorFrame()
  if not db.docked or (rxpAnchor and rxpAnchor:IsShown()) then
    barFrame:Show()
  else
    barFrame:Hide()
    if drawerFrame then drawerFrame:Hide() end
  end

  -- Category strip (visible solo)
  if catText and catText:IsShown() then
    local grp = snap.guideGroup or ""
    if grp == "" then
      catText:SetText("|cff778899Cat:|r |cff64748b(none)|r")
    else
      local isDual = string.find(string.lower(grp), "dualbox", 1, true) ~= nil
      catText:SetText((isDual and "|cff7dd3fcCat:|r |cff4ade80" or "|cfffbbf24Cat:|r |cfffbbf24") .. grp .. "|r")
    end
  end

  -- Count unskipped candidates
  local unskippedCount = 0
  for _, c in ipairs(snap.candidates or {}) do
    if not c.isSkipped then unskippedCount = unskippedCount + 1 end
  end

  -- Check if standing on a missing/orphan step (highest priority!), safe to jump to next guide, or on a skippable step
  local curOrphan = snap.currentStepOrphan
  local safeJumpNext = (not curOrphan) and snap.isOutleveled and snap.nextGuideName and (#(snap.bridgeItems or {}) == 0)
  local curSkip = (not curOrphan and not safeJumpNext and snap.isAhead and snap.currentStepSkip) or nil
  if curOrphan then
    statusDot:SetColorTexture(0.95, 0.34, 0.38, 1)
    ApplyBox(barFrame, { 0.20, 0.06, 0.08, 0.96 }, { 0.95, 0.34, 0.38, 1 })
    mainText:ClearAllPoints()
    mainText:SetPoint("LEFT", statusDot, "RIGHT", 6, 0)
    mainText:SetPoint("RIGHT", quickSkipBtn, "LEFT", -6, 0)
    mainText:SetText("|cffff7b82Missing:|r " .. tostring(curOrphan.name))
    restedBadge:Hide()
    countBadge:Hide()
    quickSkipBtn.label:SetText("Skip ->")
    quickSkipBtn:SetScript("OnClick", function()
      SS.Engine.SkipQuestChain(curOrphan.chainIds or { curOrphan.primaryQid }, curOrphan.name, "not in quest log", true)
    end)
    quickSkipBtn:Show()
  elseif safeJumpNext then
    statusDot:SetColorTexture(0.75, 0.52, 0.98, 1)
    ApplyBox(barFrame, { 0.13, 0.08, 0.20, 0.96 }, { 0.72, 0.48, 0.98, 1 })
    mainText:ClearAllPoints()
    mainText:SetPoint("LEFT", statusDot, "RIGHT", 6, 0)
    mainText:SetPoint("RIGHT", quickSkipBtn, "LEFT", -6, 0)
    mainText:SetText("|cffd8b4feNext:|r " .. tostring(snap.nextGuideName))
    restedBadge:Hide()
    countBadge:Hide()
    quickSkipBtn.label:SetText("Next ->")
    quickSkipBtn:SetScript("OnClick", function()
      SS.Engine.LoadNextGuide()
    end)
    quickSkipBtn:Show()
  elseif curSkip then
    statusDot:SetColorTexture(C.gold[1], C.gold[2], C.gold[3], 1)
    ApplyBox(barFrame, { 0.13, 0.11, 0.06, 0.96 }, C.gold)
    mainText:ClearAllPoints()
    mainText:SetPoint("LEFT", statusDot, "RIGHT", 6, 0)
    mainText:SetPoint("RIGHT", quickSkipBtn, "LEFT", -6, 0)
    mainText:SetText("|cfffde68aSkip?|r " .. tostring(curSkip.name))
    restedBadge:Hide()
    countBadge:Hide()
    quickSkipBtn.label:SetText("Skip ->")
    quickSkipBtn:SetScript("OnClick", function()
      if curSkip.chainIds and #curSkip.chainIds > 1 then
        SS.Engine.SkipQuestChain(curSkip.chainIds, curSkip.name, curSkip.reasonText)
      else
        SS.Engine.SkipQuest(curSkip.qid, curSkip.name, curSkip.reasonText, false)
      end
    end)
    quickSkipBtn:Show()
  else
    quickSkipBtn:Hide()
    restedBadge:Show()
    countBadge:Show()
    mainText:ClearAllPoints()
    mainText:SetPoint("LEFT", statusDot, "RIGHT", 6, 0)
    mainText:SetPoint("RIGHT", restedBadge, "LEFT", -6, 0)

    local modePrefix = db.autoSkip and "|cff4ade80AUTO|r " or ""
    if not snap.expectedNow then
      statusDot:SetColorTexture(0.5, 0.55, 0.65, 1)
      ApplyBox(barFrame, C.bgBar, C.border)
      mainText:SetText(modePrefix .. "|cff94a3b8SmartSkip: No curve|r")
    elseif snap.isOutleveled then
      statusDot:SetColorTexture(0.75, 0.52, 0.98, 1)
      ApplyBox(barFrame, { 0.11, 0.08, 0.17, 0.95 }, { 0.65, 0.44, 0.92, 1 })
      local tag = snap.expressActive and "Express" or "Outleveled"
      mainText:SetText(string.format("%s|cffd8b4fe%s (+%.1f)|r", modePrefix, tag, snap.effectiveAhead or 0))
    elseif snap.isAhead then
      statusDot:SetColorTexture(C.emerald[1], C.emerald[2], C.emerald[3], 1)
      ApplyBox(barFrame, C.bgBar, { 0.20, 0.58, 0.36, 1 })
      mainText:SetText(string.format("%s|cff4ade80+%.1f Lv Ahead|r", modePrefix, snap.effectiveAhead or 0))
    elseif (snap.effectiveAhead or 0) >= -0.25 then
      statusDot:SetColorTexture(C.sky[1], C.sky[2], C.sky[3], 1)
      ApplyBox(barFrame, C.bgBar, C.border)
      mainText:SetText(string.format("%s|cffcbd5e1On Curve (%+.1f)|r", modePrefix, snap.effectiveAhead or 0))
    else
      statusDot:SetColorTexture(C.amber[1], C.amber[2], C.amber[3], 1)
      ApplyBox(barFrame, C.bgBar, { 0.65, 0.45, 0.16, 1 })
      mainText:SetText(string.format("%s|cfffbbf24%.1f Lv Behind|r", modePrefix, snap.effectiveAhead or 0))
    end

    local barW = barFrame:GetWidth() or 295
    local compactBar = (barW > 0 and barW < 252)
    if (snap.restedPct or 0) >= 10 and not compactBar then
      restedBadge:SetText(string.format("|cff38bdf8R:%d%%|r", snap.restedPct))
    else
      restedBadge:SetText("")
    end
    if unskippedCount > 0 and snap.isAhead then
      countBadge:SetText(string.format("|cfffde68a%d skip%s|r", unskippedCount, unskippedCount == 1 and "" or "s"))
    elseif unskippedCount > 0 then
      countBadge:SetText(string.format("|cff94a3b8%d opt|r", unskippedCount))
    else
      countBadge:SetText("|cff64748b0|r")
    end
  end

  expandBtn:SetText(db.drawerOpen and "^" or "v")
  RenderDrawer(snap)
  UI.ApplyCardHighlights(snap)
end
