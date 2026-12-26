local NR = NS
local fails, checks = 0, 0
local function check(name, ok)
  checks = checks + 1
  if not ok then fails = fails + 1 print("FAIL  " .. name) end
end
local function case(name, fn)
  local ok, err = pcall(fn)
  if not ok then fails = fails + 1 print("ERROR " .. name .. ": " .. tostring(err)) end
end

SPELLS = { [51300] = "Blacksmithing", [51304] = "Alchemy", [45542] = "First Aid", [51313] = "Enchanting",
  [2330] = "Minor Healing Potion", [3170] = "Weak Troll's Blood Elixir", [2329] = "Elixir of Lion's Strength",
  [16985] = "Corruption", [60893] = "Northrend Alchemy Research" }
ITEMS[118] = { name = "Minor Healing Potion", { "Potion", "Rare" }, "Use: Restores health" }
ITEMS[6211] = { name = "Recipe: Known One", "Already known" }
ITEMS[2553] = { name = "Recipe: Unknown One", "Use: Teaches you" }
ITEMS[777777] = { name = "Plain Sword", "Damage" }
SKILLS = { { header = "Professions", open = false, { "Alchemy", 440, 450 }, { "Blacksmithing", 300, 375 } },
  { header = "Class Skills", open = true, { "Affliction", 400, 400 } } }
BOOK = { "Corruption", "First Aid" }

FIRE("ADDON_LOADED", "NavigatorRec")
FIRE("PLAYER_ENTERING_WORLD")
TICK(10)

local function tip(slot)
  GameTooltip:SetOwner(UIParent)
  GameTooltip:SetBagItem(0, slot)
  return GameTooltip
end

case("tooltip", function()
  local base = 3
  local t = tip(118)
  check("crafted item gets extra lines", t:NumLines() > base)
  check("box covers every line", t:GetHeight() == t:NumLines() * 14)
  t = tip(777777)
  check("other items are untouched", t:NumLines() == 2 and t:GetHeight() == 28)
  -- hidden tooltip must stay hidden (ItemRefTooltip toggles off on a second click)
  GameTooltip:Hide()
  GameTooltip:SetBagItem(0, 118)
  check("hidden tooltip is not reopened", not GameTooltip:IsShown())
end)

case("item details in the addon window", function()
  local a = NR:ReadItemLines(118)
  local b = NR:ReadItemLines(118)
  check("real lines are read", a and #a == 3 and a[1].text == "Minor Healing Potion")
  check("and read again after hiding", b and #b == 3)
  check("right column is joined", a and a[2].text == "Potion   Rare")
  local c = NR:ReadItemLines(6211)
  check("stale right column is ignored", c and c[2].text == "Already known")
  ITEMS[118].cached = false
  check("uncached item falls back to the database", NR:ReadItemLines(118) == nil)
  ITEMS[118].cached = nil
  check("helper tooltip stays hidden", not NavigatorRecCacheTooltip:IsShown())
end)

case("skills", function()
  check("professions in a collapsed group are found", NR:HasProfession(1) and NR:HasProfession(2))
  check("rank and maximum", NR.skills[1] == 440 and NR.skillMax[1] == 450)
  check("group is collapsed again", SKILLS[1].open == false)
  local n = SKILLCHANGES
  TICK(5)
  check("no endless rescan", SKILLCHANGES == n)
  NR:ScanSkills()
  check("kept while the group stays collapsed", NR.skills[1] == 440)
end)

case("no false positives", function()
  check("warlock Corruption is not the axe recipe", not NR:IsKnown(16985))
  check("profession rank is not a recipe", NR.Data.R[10846] == nil)
end)

local function trade(t)
  t.text, t.sub = t.text or "", t.sub or 0
  TradeSkillFrameAvailableFilterCheckButton.checked = t.makeable
  TRADE = t
  FIRE("TRADE_SKILL_SHOW")
  TICK(2)
end

case("trade window", function()
  check("unknown before opening", not NR:IsKnown(2330))
  local t = { name = "Alchemy", makeable = true, sub = 2, text = "zzz",
    { header = "Potion", open = false, { 2330, "Minor Healing Potion" } },
    { header = "Elixir", open = true, { 3170, "Weak Troll's Blood Elixir" } },
    { header = "Research", open = true, { 60893, "Northrend Alchemy Research" } } }
  trade(t)
  check("collapsed group", NR:IsKnown(2330))
  check("filtered rows", NR:IsKnown(3170))
  check("research recipe is in the database", NR:IsKnown(60893))
  check("filters restored", t.makeable == true and t.sub == 2 and t.text == "zzz")
  check("groups restored", t[1].open == false and t[2].open == true)
  local n = t.changes
  TICK(5)
  check("window is left alone afterwards", t.changes == n)
  check("saved for this character", NavigatorRecDB.known["Tester-Icecrown"].r[2330])
end)

case("profession link", function()
  local LINEN, HEAVY_LINEN, WOOL, HEAVY_WOOL, SILK, FROST = 3275, 3276, 3277, 3278, 7928, 45545
  local function firstAid(bits, spell)
    LINKS["First Aid"] = (spell or 3273) .. ":95:150:F00D1:" .. bits
    FIRE("SPELLS_CHANGED") TICK(2)
  end
  local function count()
    local n = 0
    for _, sid in ipairs(NR.idx.profRecipes[6]) do if NR:IsKnown(sid) then n = n + 1 end end
    return n
  end
  local stored = NavigatorRecDB.known["Tester-Icecrown"].r

  -- błędny wpis z dawnej wersji i okno rzemiosła zamknięte przez cały test
  TRADE = nil
  NR:MarkKnown(FROST)
  check("wrong entry is stored at first", stored[FROST])

  firstAid("cAAAAA")
  check("known bandages", NR:IsKnown(LINEN) and NR:IsKnown(HEAVY_LINEN) and NR:IsKnown(WOOL))
  check("unknown bandages", not NR:IsKnown(HEAVY_WOOL) and not NR:IsKnown(SILK))
  check("wrong entry is removed, also from the save", not NR:IsKnown(FROST) and not stored[FROST])
  check("nothing else is marked", count() == 3)
  check("saved", stored[WOOL] and NR:HasProfession(6))
  check("rank comes from the link", NR.skills[6] == 95 and NR.skillMax[6] == 150)
  check("other professions are untouched", NR:IsKnown(2330))

  firstAid("8AAAAA")
  check("a newly learned bandage", NR:IsKnown(HEAVY_WOOL) and count() == 4)
  firstAid("EAAAoA", 3274)
  check("death knight rows", NR:IsKnown(LINEN) and NR:IsKnown(HEAVY_LINEN) and NR:IsKnown(WOOL) and count() == 3)
  firstAid("8bffAA", 45542)
  check("complete list", count() == 17)

  firstAid("AAAAAA")
  check("an empty list proves nothing", count() == 17)
  firstAid("cAAAAAA")
  check("a list of another length is ignored", count() == 17)
  CHAT = {}
  NR:SlashCommand("scan")
  check("and reported", table.concat(CHAT, " "):find("7 znakow zamiast 6", 1, true))

  -- receptura tylko dla wybranych klas: brak bitu nic nie znaczy
  local goggles
  for _, id in ipairs(NavigatorRec_Links[5]) do if id < 0 then goggles = -id break end end
  NR:MarkKnown(goggles)
  local pi, res = NR:ReadTradeLink("trade:51306:450:450:F00D1:" .. ("/"):rep(1) .. ("A"):rep(53))
  check("class recipe is kept", pi == 5 and res.known > 0 and NR:IsKnown(goggles))

  for p, run in pairs(NavigatorRec_Links) do
    local inRun, missing = {}, 0
    for _, id in ipairs(run) do inRun[math.abs(id)] = true end
    for _, sid in ipairs(NR.idx.profRecipes[p]) do if not inRun[sid] then missing = missing + 1 end end
    check("every recipe has a bit: " .. p, missing == 0)
  end
  LINKS = {}
end)

case("someone else's window", function()
  trade({ name = "Alchemy", linked = true, { header = "Elixir", open = true, { 2329, "Elixir of Lion's Strength" } } })
  check("linked window is skipped", not NR:IsKnown(2329))
  TRADE = nil
end)

case("learning", function()
  FIRE("CHAT_MSG_SYSTEM", "You have learned how to create a new item: Elixir of Lion's Strength.")
  check("learned with the window closed", NR:IsKnown(2329))
  FIRE("CHAT_MSG_SYSTEM", "You have unlearned something.")
  local known, unknown = NR.idx.itemRecipes[6211], NR.idx.itemRecipes[2553]
  if known and unknown then
    tip(2553)
    check("unknown recipe item stays unknown", not NR:IsKnown(unknown[1]))
    tip(6211)
    check("'Already known' marks the recipe", NR:IsKnown(known[1]))
  else check("test items exist", false) end
end)

case("dropped profession", function()
  local bs
  for sid, r in pairs(NR.Data.R) do if r.p == 2 then bs = sid break end end
  NR:MarkKnown(bs)
  SKILLS[1].open = true
  FIRE("SKILL_LINES_CHANGED") TICK(2)
  check("kept while the profession is there", NR:IsKnown(bs))
  local all = SKILLS
  SKILLS = {}
  FIRE("SKILL_LINES_CHANGED") TICK(2)
  check("an empty skill list proves nothing", NR:IsKnown(bs))
  SKILLS = all
  table.remove(SKILLS[1], 2)
  FIRE("SKILL_LINES_CHANGED") TICK(2)
  check("forgotten after dropping it", not NR:IsKnown(bs) and not NavigatorRecDB.known["Tester-Icecrown"].r[bs])
  check("other professions are kept", NR:IsKnown(2330))
end)

case("unknown link id", function()
  local eid, sid
  for e, l in pairs(NR.idx.enchantRecipes) do
    if not NR.Data.R[e] and #l == 1 and not NR:IsKnown(l[1]) then eid, sid = e, l[1] break end
  end
  trade({ name = "Alchemy", { header = "X", open = true, { eid, "Custom server recipe" } } })
  check("does not mark an unrelated recipe", not NR:IsKnown(sid))
  TRADE = nil
end)

case("map", function()
  -- wejście do innej strefy przy zamkniętej mapie
  PLAYERMAP, ZONE = 11, "The Barrens (local)"
  FIRE("ZONE_CHANGED_NEW_AREA")
  check("player zone follows the player", NR.playerAreaID == 11)
  check("old zone keeps its name", NR:GetZoneName(4) == "Durotar")
  check("new zone gets the client's name", NR:GetZoneName(11) == "The Barrens (local)")

  -- każdy pin, zwykły i wyróżniony, stoi dokładnie w swoim punkcie
  WorldMapFrame.shown = true
  local wrong, selected, total = 0, 0, 0
  for nid, n in pairs(NR.Data.N) do
    local s = NR:GetBestSpot(nid)
    local rs = NR.idx.npcRecipes[nid]
    if s and rs then
      NR.selectedRecipe = rs[1]
      TERRAIN, LEVEL = nil, 0
      NR.Map:ShowArea(s.a, s.v, rs[1])
      local hit
      for _, f in ipairs(FRAMES) do
        if f.npcID == nid and f.shown then
          hit = f
          local sc = f.scale or 1
          if math.abs(f.point[4] * sc - s.x * 10) > 0.01 or math.abs(f.point[5] * sc + s.y * 5) > 0.01 then wrong = wrong + 1 end
          if f.hl.shown then selected = selected + 1 end
        end
      end
      if not hit then wrong = wrong + 1 end
      total = total + 1
    end
  end
  check("every NPC pin is at its own point (" .. wrong .. " of " .. total .. " wrong)", wrong == 0 and total > 700)
  check("and highlighted", selected == total)
  WorldMapFrame.shown = false

  -- piętra z mapą terenu
  local area
  for _, a in pairs(NR.Data.A) do if a.f and a.f[1] and a.f[2] then area = a break end end
  TERRAIN = true
  LEVEL = 1 check("terrain level is not a floor", NR:ActiveVariant(area) == 0)
  LEVEL = 2 check("floors are shifted by one", NR:ActiveVariant(area) == 1)
  TERRAIN, LEVEL = nil, 0
end)

case("window", function()
  NR:SlashCommand("")
  NR:SlashCommand("scan")
  for sid in pairs(NR.Data.R) do if sid > 55000 and sid < 70000 then NR.GUI:ShowRecipe(sid) end end
  for _, m in ipairs(CHAT) do check("chat: " .. m, not m:lower():find("attempt to")) end
end)

print(checks .. " checks, " .. fails .. " failed")
FAILED = fails
