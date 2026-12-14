-- Tests for the skip analysis. They run outside the game, from the repository root:
--
--   lua5.1 tests/run.lua
--
-- Each test loads the real Core.lua and Analyzer.lua against a fake game: a RestedXP
-- guide and a QuestieDB quest table, both written out in the test itself.

local ADDON_DIR = "RXPSmartSkip/"

-- QuestieDB's dungeon list, in its own format: [zoneId] = { name, alternativeZoneIds }
local WAILING_CAVERNS, RAZORFEN_KRAUL_QUESTS = 718, 1717
local DUNGEONS = { [WAILING_CAVERNS] = { "Wailing Caverns" }, [491] = { "Razorfen Kraul", { RAZORFEN_KRAUL_QUESTS } } }

-- Runs the analysis for `guide`, with `questDB` standing in for QuestieDB.
-- `settings` overrides the addon's defaults.
local function Analyze(guide, questDB, settings)
  _G.RXPSmartSkipDB = { settings = settings }
  _G.RXPCData = { currentStep = 1 }
  _G.RXPGuides = _G.RXPGuides or {}
  _G.RXPGuides.currentGuide = guide
  _G.GetLibQuestieDB = function()
    return {
      Quest = {
        Get = function(qid, field) return questDB[qid] and questDB[qid][field] end,
        GetAllIds = function()
          local ids = {}
          for qid in pairs(questDB) do table.insert(ids, qid) end
          return ids
        end,
      },
      Support = { Get = function() return { private = { dungeons = DUNGEONS } } end },
    }
  end

  local namespace = {}
  assert(loadfile(ADDON_DIR .. "Core.lua"))("RXPSmartSkip", namespace)
  assert(loadfile(ADDON_DIR .. "Analyzer.lua"))("RXPSmartSkip", namespace)
  return namespace.SS.Analyzer.Analyze()
end

-- A guide with one optional step per quest, which accepts the quest and has an objective
-- to complete (a quest with no objective counts as free XP and is always kept).
-- Optional quests are skip candidates unless something protects them, which is what these tests are about.
local function GuideAccepting(questIds)
  local steps = {}
  for _, qid in ipairs(questIds) do
    local elements = { { tag = "accept", questId = qid }, { tag = "complete", questId = qid } }
    table.insert(steps, { optional = true, elements = elements })
  end
  return { name = "Test Guide", steps = steps }
end

local function Requires(...) return { preQuestSingle = { ... } } end
local function LeadsTo(qid) return { nextQuestInChain = qid } end

local function ChainOfFirstQuest(snapshot)
  return table.concat(snapshot.currentStepInfo.chainIds, " > ")
end

local function IsSkipCandidate(snapshot, qid)
  return snapshot.candidateByQid[qid] ~= nil
end

local failures = 0
local function test(name, body)
  local ok, err = pcall(body)
  print((ok and "PASS  " or "FAIL  ") .. name .. (ok and "" or "\n      " .. tostring(err)))
  if not ok then failures = failures + 1 end
end

local function expect(actual, expected)
  if actual ~= expected then
    error(("expected %s, got %s"):format(tostring(expected), tostring(actual)), 2)
  end
end

--------------------------------------------------------------------------------------------

test("a lone optional quest is a skip candidate", function()
  local snapshot = Analyze(GuideAccepting({ 1 }), {})
  expect(IsSkipCandidate(snapshot, 1), true)
end)

test("a two-quest chain can still be skipped, and skips both", function()
  local snapshot = Analyze(GuideAccepting({ 1, 2 }), { [2] = Requires(1) })
  expect(IsSkipCandidate(snapshot, 1), true)
  expect(table.concat(snapshot.candidateByQid[1].chainIds, " > "), "1 > 2")
end)

test("a three-quest chain linked forwards is protected", function()
  local snapshot = Analyze(GuideAccepting({ 1, 2, 3 }), { [1] = LeadsTo(2), [2] = LeadsTo(3) })
  expect(ChainOfFirstQuest(snapshot), "1 > 2 > 3")
  expect(IsSkipCandidate(snapshot, 1), false)
end)

test("a three-quest chain linked only by prerequisites is protected", function()
  local snapshot = Analyze(GuideAccepting({ 1, 2, 3 }), { [2] = Requires(1), [3] = Requires(2) })
  expect(ChainOfFirstQuest(snapshot), "1 > 2 > 3")
  expect(IsSkipCandidate(snapshot, 1), false)
end)

test("a three-quest chain can be skipped when long-chain protection is turned off", function()
  local snapshot = Analyze(GuideAccepting({ 1, 2, 3 }), { [2] = Requires(1), [3] = Requires(2) }, { protectLongChains = false })
  expect(IsSkipCandidate(snapshot, 1), true)
end)

test("a chain that mixes both kinds of link is protected", function()
  -- The Forgotten Pools chain as QuestieDB records it: nothing leads on from
  -- Altered Beings (880); the link exists only as a prerequisite of quest 1489.
  local questDB = {
    [870] = LeadsTo(877),
    [877] = LeadsTo(880),
    [1489] = { preQuestSingle = { 880 }, nextQuestInChain = 1490 },
    [1490] = LeadsTo(914),
  }
  local snapshot = Analyze(GuideAccepting({ 870, 877, 880, 1489, 1490, 914 }), questDB)
  expect(ChainOfFirstQuest(snapshot), "870 > 877 > 880 > 1489 > 1490 > 914")
  expect(IsSkipCandidate(snapshot, 880), false)
end)

test("the longest branch decides, not the lowest quest ID", function()
  -- Quest 1 is followed by 2 (a dead end) and by 3 > 4 > 5.
  local questDB = { [2] = Requires(1), [3] = Requires(1), [4] = Requires(3), [5] = Requires(4) }
  local snapshot = Analyze(GuideAccepting({ 1, 2, 3, 4, 5 }), questDB)
  expect(ChainOfFirstQuest(snapshot), "1 > 3 > 4 > 5")
  expect(IsSkipCandidate(snapshot, 1), false)
end)

test("quests that require each other do not hang the analysis", function()
  local snapshot = Analyze(GuideAccepting({ 1, 2 }), { [1] = Requires(2), [2] = Requires(1) })
  expect(snapshot.quests[1].isLongChain, false)
end)

test("a chain is followed for at most eight quests after the first", function()
  local questIds, questDB = {}, {}
  for qid = 1, 12 do
    questIds[qid] = qid
    questDB[qid] = Requires(qid - 1)
  end
  local snapshot = Analyze(GuideAccepting(questIds), questDB)
  expect(#snapshot.currentStepInfo.chainIds, 9)
end)

test("a quest leading to a dungeon quest is protected, however far away the dungeon quest is", function()
  -- Only the first quest is in the guide. The rest of the chain, ending in
  -- Leaders of the Fang (914) inside Wailing Caverns, is known only to the database.
  local questDB = {
    [877] = Requires(870), [880] = Requires(877), [1489] = Requires(880), [1490] = Requires(1489),
    [914] = { preQuestSingle = { 1490 }, zoneOrSort = WAILING_CAVERNS },
  }
  local snapshot = Analyze(GuideAccepting({ 870 }), questDB)
  expect(IsSkipCandidate(snapshot, 870), false)
  expect(snapshot.currentStepInfo.reasonText, "Kept: Leads to a dungeon quest")
end)

test("the same chain is skippable when it does not end in a dungeon", function()
  local questDB = {
    [877] = Requires(870), [880] = Requires(877), [1489] = Requires(880), [1490] = Requires(1489),
    [914] = Requires(1490),
  }
  local snapshot = Analyze(GuideAccepting({ 870 }), questDB)
  expect(IsSkipCandidate(snapshot, 870), true)
end)

test("a dungeon's alternative zone IDs count as that dungeon", function()
  local questDB = { [2] = { preQuestSingle = { 1 }, zoneOrSort = RAZORFEN_KRAUL_QUESTS } }
  local snapshot = Analyze(GuideAccepting({ 1 }), questDB)
  expect(IsSkipCandidate(snapshot, 1), false)
end)

-- Runs the analysis for `thisGuide` when the next guide in the category turns in `questId`.
local function AnalyzeWithNextGuideTurningIn(questId, thisGuide, questDB, settings)
  thisGuide.next = "Next Guide"
  local nextGuide = { name = "Next Guide", steps = { { elements = { { tag = "turnin", questId = questId } } } } }

  -- RestedXP resolves the next guide to a registry entry that has no steps yet;
  -- FetchGuide parses it and returns the parsed guide as a different table.
  local registryEntry = { name = "Next Guide" }
  _G.RXPGuides = {
    ResolveNextGuide = function() return registryEntry end,
    FetchGuide = function(_, entry) return entry == registryEntry and nextGuide or entry end,
  }

  local snapshot = Analyze(thisGuide, questDB, settings)
  _G.RXPGuides = nil
  return snapshot
end

test("a quest the next guide turns in is protected", function()
  local snapshot = AnalyzeWithNextGuideTurningIn(1, GuideAccepting({ 1 }), {})
  expect(snapshot.quests[1].isBridgeQuest, true)
  expect(IsSkipCandidate(snapshot, 1), false)
end)

-- With long-chain protection turned off, a chain is still kept when it matters for another reason.
local LONG_CHAINS_UNPROTECTED = { protectLongChains = false }

test("with long-chain protection off, a chain the next guide continues is still protected", function()
  local questDB = { [2] = Requires(1), [3] = Requires(2) }
  local snapshot = AnalyzeWithNextGuideTurningIn(3, GuideAccepting({ 1, 2, 3 }), questDB, LONG_CHAINS_UNPROTECTED)
  expect(IsSkipCandidate(snapshot, 1), false)
  expect(IsSkipCandidate(snapshot, 2), false)
end)

test("with long-chain protection off, a chain ending in a dungeon is still protected", function()
  local questDB = { [2] = Requires(1), [3] = { preQuestSingle = { 2 }, zoneOrSort = WAILING_CAVERNS } }
  local snapshot = Analyze(GuideAccepting({ 1, 2, 3 }), questDB, LONG_CHAINS_UNPROTECTED)
  expect(IsSkipCandidate(snapshot, 1), false)
  expect(IsSkipCandidate(snapshot, 2), false)
end)

--------------------------------------------------------------------------------------------

print(failures == 0 and "\nAll tests passed." or ("\n" .. failures .. " test(s) failed."))
os.exit(failures == 0 and 0 or 1)
