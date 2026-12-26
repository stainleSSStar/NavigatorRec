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

case("gathering", function()
  local GA, GUI = NR.Gather, NR.GUI
  local saved = SKILLS
  local gather = { header = "Gathering", open = false,
    { "Herbalism", 60, 150, 15 }, { "Mining", 74, 75 }, { "Skinning", 50, 75 }, { "Lockpicking", 70, 100 } }
  SKILLS = { gather }
  NR.skillsUnfolded = nil
  FIRE("SKILL_LINES_CHANGED") TICK(2)

  local function find(cat, name, req)
    for _, e in ipairs(GA:Entries(cat)) do
      if GA:Name(e) == name and (not req or e.req == req) then return e end
    end
    error("no entry: " .. name)
  end
  local function tierAt(cat, name, rank, bonus)
    local key = cat == "smelt" and "mine" or cat
    local old = NR.gatherSkills[key]
    NR.gatherSkills[key] = { rank = rank, bonus = bonus or 0, max = 450 }
    local t = GA:Tier(find(cat, name))
    NR.gatherSkills[key] = old
    return t
  end

  -- umiejętności, także w zwiniętej grupie
  local rank, total, cap = GA:Skill("herb")
  check("herbalism with racial bonus", rank == 60 and total == 75 and cap == 150)
  check("skinning and lockpicking", GA:Skill("skin") == 50 and GA:Skill("lock") == 70)
  check("smelting uses mining", GA:Skill("smelt") == 74)

  -- progi: +25 żółty, +50 zielony, +100 szary; wymaganie liczy premię, szansa nie
  for _, v in ipairs({ { 64, 5 }, { 65, 1 }, { 89, 1 }, { 90, 2 }, { 114, 2 }, { 115, 3 }, { 164, 3 }, { 165, 4 } }) do
    check("Tin Vein at " .. v[1], tierAt("mine", "Tin Vein", v[1]) == v[2])
  end
  check("bonus opens Briarthorn", tierAt("herb", "Briarthorn", 60) == 5 and tierAt("herb", "Briarthorn", 60, 15) == 1)
  check("Copper Vein goes grey", tierAt("mine", "Copper Vein", 101) == 4)

  -- skórowanie: poziom moba x 5, a dla 10-19 (poziom - 10) x 10
  local function mob(lo, hi) return GA:Tier({ cat = "skin", m = { l = lo, h = hi, n = "x" } }) end
  NR.gatherSkills.skin.rank = 50
  check("skinning levels", mob(15, 15) == 1 and mob(16, 16) == 5 and mob(14, 16) == 1 and mob(5, 5) == 3)
  NR.gatherSkills.skin.rank = 150
  check("skinning above 20", mob(30, 30) == 1 and mob(31, 31) == 5 and mob(20, 20) == 3 and mob(9, 9) == 4)
  NR.gatherSkills.skin.rank = 50

  -- ranking: najlepsze na górze, nic bez punktu ani za trudnego
  for _, c in ipairs(GA.cats) do
    local list = GA:List(c.key, "points", "", false)
    local bad = 0
    for _, e in ipairs(list) do if e.tier < 1 or e.tier > 3 then bad = bad + 1 end end
    check("only skill-ups: " .. c.key, #list > 0 and bad == 0)
    for _, e in ipairs(GA:List(c.key, "all", "", false)) do
      local d = GA:Details(e)
      check("details: " .. e.key, #d.sources > 0 and d.name ~= "" and not d.sub:find("ga_") and not d.sub:find("%%"))
    end
  end
  check("best herb first", GA:List("herb", "points", "", false)[1].name == "Briarthorn")
  check("too hard", GA:List("mine", "hard", "", false)[1].req > 74)
  check("search by mob", #GA:List("skin", "all", "zhevra runner", false) == 1)
  check("Mulgore is marked for Alliance", GA:Tier(find("skin", "Mulgore")) <= 5)

  -- lockboxy: z kieszeni, z właściwych stref i tylko od wrogów
  local junk
  for _, e in ipairs(GA:Entries("lock")) do if e.b and e.b.i == 16883 then junk = e end end
  local stolen, zones = GA:Details(junk), 0
  for _, s in ipairs(stolen.sources) do if s.layer then zones = zones + 1 end end
  check("where to steal Worn Junkbox", zones > 10 and junk.req == 70)
  local friends = 0
  for _, s in ipairs(stolen.sources) do
    for _, l in ipairs(s.layer and s.layer.list or {}) do if l.src.f == 1 then friends = friends + 1 end end
  end
  check("no friendly targets", friends == 0)

  -- punkty mieszczą się na mapach istniejących stref
  local spots, off = 0, 0
  for _, list in ipairs({ NavigatorRec_Gather.O, NavigatorRec_Gather.M }) do
    for _, src in ipairs(list) do
      for wid in pairs(src.p or {}) do
        local pts = GA:Points(src, wid)
        if not NR.Data.A[wid] or #pts == 0 or #pts % 2 == 1 then off = off + 1 end
        for _, v in ipairs(pts) do if not (v >= 0 and v <= 100.1) then off = off + 1 end end
        spots = spots + #pts / 2
      end
    end
  end
  check("spots are on the maps (" .. spots .. ")", off == 0 and spots > 30000)

  -- wytapianie: składnik prowadzi do żyły
  local tin = GA:Details(find("smelt", NR:GetRecipeName(3304)))
  local go
  for _, s in ipairs(tin.sources) do go = go or s.go end
  check("reagent leads to the vein", go and go.name == "Tin Vein")
  for _, sid in ipairs(NR.idx.profRecipes[10]) do
    check("reagents known: " .. sid, #(NavigatorRec_Gather.S[sid] or {}) >= 2)
  end

  -- okno
  GUI:ShowGather("mine")
  check("tab opens", GUI:Mode() == "gather" and GUI.rows[1].entry and GUI.rows[1].name.text == "Tin Vein")
  check("profession rows are hidden", not GUI.profButtons[1]:IsShown() and GUI.catButtons.gather[2]:IsShown() and not GUI.catButtons.train[2]:IsShown())
  GUI.rows[1].scripts.OnClick(GUI.rows[1])
  check("details are filled", GUI.detailName.text == "Tin Vein" and #GUI.sources > 5)
  local zone
  for _, s in ipairs(GUI.sources) do if s.layer and not zone then zone = s end end
  GUI:SourceClicked(zone)
  TICK(2)
  local function shown()
    local n = 0
    for _, f in ipairs(FRAMES) do if f.data and f.shown then n = n + 1 end end
    return n
  end
  check("zone opens on the map with pins", MAPID == zone.wid and shown() > 5 and shown() == NR.Map.gatherCount)
  local pin
  for _, f in ipairs(FRAMES) do if f.data and f.shown then pin = f end end
  check("pin position", math.abs(pin.point[4] - pin.data.x * 10) < 0.01 and math.abs(pin.point[5] + pin.data.y * 5) < 0.01)
  pin.scripts.OnEnter(pin)
  local frames = #FRAMES
  NR.Map:Update()
  check("no new frames on refresh", #FRAMES == frames)
  pin.scripts.OnClick(pin, "RightButton")
  check("right click clears the layer", shown() == 0 and NR.layer == nil)

  -- wszystkie zamki naraz i limit pinów
  GUI:ShowGather("lock")
  GUI.npcClear.scripts.OnClick()
  check("lockable chests on the map", NR.layer and NR.layer.cat == "lock" and shown() > 0)
  NR:SlashCommand("gather skin map")
  check("pin limit", shown() > 100 and shown() <= 350 and NR.Map.gatherCount >= shown())
  for _ = 1, 6 do NR.Map.gatherBtn.scripts.OnClick(NR.Map.gatherBtn, "LeftButton") end
  NR.Map.gatherBtn.scripts.OnClick(NR.Map.gatherBtn, "RightButton")
  check("map button turns off", NR.layer == nil and shown() == 0)

  -- nowy poziom przy zwiniętej grupie
  FIRE("CHAT_MSG_SKILL", "Your skill in Herbalism has increased to 61.")
  FIRE("CHAT_MSG_SKILL", "Your skill in Mining has increased to 75.")
  check("skill-up message", GA:Skill("herb") == 61 and GA:Skill("mine") == 75 and NR.skills[10] == 75)
  GUI:ShowGather("mine")
  check("rank limit is reported", GUI.status.text:find("trenera") ~= nil)

  -- powrót do receptur
  GUI:SetMode("all")
  check("recipes are back", GUI.rows[1].sid and not GUI.rows[1].entry and GUI.profButtons[1]:IsShown() and not GUI.catButtons.gather[1]:IsShown())
  GUI:ShowGather("herb")
  GUI:ShowRecipe(2330)
  check("recipe link leaves the tab", GUI:Mode() ~= "gather" and GUI.selected == 2330)
  for _, lang in ipairs({ "en", "pl" }) do
    NR:SlashCommand("lang " .. lang)
    for _, c in ipairs(GA.cats) do GUI:ShowGather(c.key) end
  end
  for key in pairs(NR.Locales.pl) do check("translated: " .. key, NR.Locales.en[key]) end

  -- postać bez umiejętności
  SKILLS = { { header = "Class Skills", open = true, { "Affliction", 400, 400 } } }
  NR.gatherSkills, NR.skills = nil, {}
  FIRE("SKILL_LINES_CHANGED") TICK(2)
  check("no skill", GA:Skill("lock") == nil and #GA:List("lock", "points", "", false) > 50)
  for _, c in ipairs(GA.cats) do
    GUI:ShowGather(c.key)
    GUI.rows[1].scripts.OnClick(GUI.rows[1])
  end
  SKILLS = saved
  GUI:SetMode("mine")
  WorldMapFrame.shown = false
end)

case("training", function()
  local TR, GUI = NR.Train, NR.GUI
  local T = NavigatorRec_Train
  local saved, savedKnown = SKILLS, IsSpellKnown
  local RIDES = {}
  function IsSpellKnown(id) return RIDES[id] or false end
  local function player(level, skills, side, race, class)
    LEVELOFPLAYER, SIDE, RACE, CLASS = level, side or "Alliance", race or "Human", class or "WARRIOR"
    SKILLS = { { header = "Professions", open = true } }
    for _, s in ipairs(skills or {}) do table.insert(SKILLS[1], s) end
    NR.gatherSkills, NR.skills, NR.skillMax, NR.myProfs, NR.knownSpells = nil, nil, nil, nil, nil
    NR.scanInfo, NR.spellTabNames = nil, nil
    NR:ScanSkills()
  end
  local function state(key) return (TR:State(TR.byKey[key])) end
  local function text(srcs)
    local t = {}
    for _, s in ipairs(srcs) do t[#t + 1] = s.text end
    return table.concat(t, "\n")
  end
  NR:SlashCommand("lang pl")
  TR:Entries()

  -- każda profesja ma sześć progów, każdy próg ma trenerów obu stron
  local profs = 0
  for key, ranks in pairs(T.R) do
    profs = profs + 1
    check("ranks of " .. key, #ranks == (key == "ride" and 5 or 6))
    for r, d in ipairs(ranks) do
      local a, h = 0, 0
      for _, id in ipairs(d.t) do
        if T.N[id].f ~= 2 then a = a + 1 end
        if T.N[id].f ~= 1 then h = h + 1 end
      end
      check("trainers " .. key .. r, a > 0 and h > 0 and d.m > 0 and d.s > 0)
      local prev = ranks[r - 1]
      if prev and not (key == "ride" and r == 5) then
        check("order " .. key .. r, d.q > prev.q and (d.m >= prev.m or key == "fa") and (d.l >= prev.l))
        if key ~= "ride" then check("skill " .. key .. r, d.q == (r - 1) * 75 - 25) end
      end
    end
  end
  check("all professions", profs == 15)
  for id, n in pairs(T.N) do
    for _, s in ipairs(n.sp) do
      check("npc spot " .. id, NR.Data.A[s.a] and (not s.x or s.x >= 0 and s.x <= 100 and s.y >= 0 and s.y <= 100))
    end
  end

  -- First Aid 225 -> 300: poziom 35, skill 200
  player(34, { { "First Aid", 200, 225 }, { "Mining", 210, 225 } })
  check("first aid level", state("fa4") == 4)
  player(35, { { "First Aid", 199, 225 }, { "Mining", 210, 225 } })
  check("first aid skill", state("fa4") == 3 and state("fa3") == 1 and state("fa5") == 5)
  player(35, { { "First Aid", 200, 225 }, { "Mining", 210, 225 } })
  check("first aid now", state("fa4") == 2 and #select(2, TR:State(TR.byKey.fa4)) == 0)
  local d = TR:Details(TR.byKey.fa4)
  check("first aid details", d.info1:find("35", 1, true) and d.info1:find("200", 1, true)
    and d.info3:find("225", 1, true) and d.info3:find("300", 1, true))
  check("first aid name", TR:Name(TR.byKey.fa4) == "First Aid: Artisan, 225 -> 300")
  -- Artisan Mining: poziom 25
  check("artisan mining", state("mine24") == 2 and T.R.mine[4].l == 25 and T.R.mine[5].l == 40 and T.R.mine[6].l == 55)
  player(24, { { "Mining", 210, 225 } })
  check("artisan mining too early", state("mine24") == 4)
  check("mine only", #TR:List("mine", "all", "", false) == 11 and #TR:List("mine", "now", "", false) == 1)
  check("all sorted by level", (function()
    local list = TR:List("all", "all", "", false)
    for i = 2, #list do if list[i].d.l < list[i - 1].d.l then return false end end
    return #list == 14 * 6 + 5
  end)())
  check("search by rank", #TR:List("all", "all", "artisan", false) == 15)

  -- trzecia główna profesja
  player(30, { { "Mining", 80, 150 }, { "Herbalism", 80, 150 } })
  check("no slot", state("alch1") == 7 and state("skin1") == 7 and state("fish1") == 2 and state("herb3") == 3)
  player(30, { { "Mining", 80, 150 } })
  check("free slot", state("alch1") == 2 and state("skin1") == 2)
  -- profesja znana, ale jej poziom nie
  NR.myProfs[1] = true NR.skills[1] = nil
  check("unknown level", state("alch2") == 0)

  -- Riding: z listy umiejętności, z zaklęcia, bez niczego
  for _, v in ipairs({ { 19, 0, 4 }, { 20, 0, 2 }, { 39, 75, 1, 4 }, { 40, 75, 1, 2 }, { 60, 150, 1, 1, 2 },
    { 70, 225, 1, 1, 1, 2, 4 }, { 77, 225, 1, 1, 1, 2, 2 }, { 80, 300, 1, 1, 1, 1, 2 }, { 80, 0, 2, 5, 5, 5, 5 } }) do
    player(v[1], v[2] > 0 and { { "Riding", v[2], v[2] } } or {})
    for i = 3, #v do check("riding " .. v[1] .. "/" .. v[2] .. " rank " .. i - 2, state("ride" .. i - 2) == v[i]) end
  end
  player(80, {})
  RIDES = { [34091] = true, [54197] = true }
  check("riding from spells", state("ride1") == 1 and state("ride4") == 1 and state("ride5") == 1)
  RIDES = {}

  -- trenerzy: własna frakcja, klik prowadzi na mapę z jednym wyróżnionym pinem
  for _, v in ipairs({ { "Alliance", "Randal Hunter", "Kildar" }, { "Horde", "Kildar", "Randal Hunter" } }) do
    player(20, {}, v[1], v[1] == "Horde" and "Orc" or "Human")
    local t = text(TR:Details(TR.byKey.ride1).sources)
    check("trainers for " .. v[1], t:find(v[2], 1, true) and not t:find(v[3], 1, true))
  end
  player(20, {}, "Alliance", "Human", "PALADIN")
  check("paladin hint", text(TR:Details(TR.byKey.ride1).sources):find("paladyn", 1, true))
  GUI:ShowPanel("train", "ride", "ride1")
  check("tab opens", GUI:Mode() == "train" and GUI.detailName.text == "Riding: Apprentice (75)" and #GUI.sources > 5)
  check("columns", GUI.catButtons.train[1]:IsShown() and not GUI.catButtons.gather[1]:IsShown() and not GUI.profButtons[1]:IsShown())
  local src
  for _, s in ipairs(GUI.sources) do if s.npc and s.text:find("Randal") then src = s end end
  local function focused()
    local n, pin = 0
    for _, f in ipairs(FRAMES) do if f.focus and f.shown then n, pin = n + 1, f end end
    return n, pin
  end
  GUI:SourceClicked(src) TICK(2)
  local n, pin = focused()
  check("trainer pin", MAPID == 30 and n == 1 and pin.npcID == 4732)
  pin.scripts.OnEnter(pin)
  pin.scripts.OnClick(pin, "LeftButton")
  check("pin opens details", GUI:Mode() == "train" and GUI.entryKey == "ride1")
  pin.scripts.OnClick(pin, "RightButton")
  check("pin removed", focused() == 0 and NR.focus == nil)
  -- krok na liście progów wybiera pozycję, bez zmiany kategorii
  GUI:ShowPanel("train", "mine") GUI:SelectEntry("ride1")
  for _, s in ipairs(GUI.sources) do if s.go and s.go.key == "ride2" then src = s end end
  GUI:SourceClicked(src)
  check("step click", GUI.entryKey == "ride2" and GUI.cat == "mine" and GUI.detailName.text == "Riding: Journeyman (150)")

  -- wierzchowce: tylko dla tej postaci, z ceną, reputacją i sprzedawcą
  local function mount(id) for _, e in ipairs(TR:List("mount", "all", "", false)) do if e.item == id then return e end end end
  player(20, { { "Riding", 75, 75 } })
  check("own race mount", mount(5656).state == 2 and mount(5872).state == 6 and mount(5668) == nil)
  check("vendor row", text(TR:Details(mount(5656)).sources):find("Katie Hunter", 1, true))
  check("faster mount", mount(18777).state == 3 and mount(47179) == nil and mount(40775) == nil)
  REPS = { { "Ironforge", 8 } }
  check("exalted elsewhere", mount(5872).state == 2)
  REPS = {}
  MOUNTS = { 458 }
  check("owned mount", mount(5656).state == 1 and #TR:List("mount", "known", "", false) == 1)
  MOUNTS = {}
  check("race-only mounts", mount(46752) and not mount(46758) and mount(46762) and not mount(46748))
  player(80, { { "Riding", 300, 300 } }, "Horde", "Orc", "DEATHKNIGHT")
  check("horde death knight", mount(40775) and mount(5668) and not mount(5656) and mount(44690).state == 2)
  check("no riding letter for dk", not text(TR:Details(TR.byKey.ride1).sources):find("list z zadaniem", 1, true))
  local seen = {}
  for _, v in ipairs(T.V) do
    check("mount " .. v.i, not seen[v.i] and v.s and T.I[v.i] and (v.m or v.c) and #v.v > 0 and (v.q >= 75 and v.l >= 20))
    seen[v.i] = true
    if v.g then check("faction " .. v.g, NR.Data.F[v.g]) end
  end

  -- cały interfejs dla różnych postaci, w obu językach; żaden tekst nie jest kluczem
  local rows = 0
  for _, lang in ipairs({ "en", "pl" }) do
    NR:SlashCommand("lang " .. lang)
    for _, p in ipairs({ { 1, {} }, { 45, { { "First Aid", 225, 225 }, { "Mining", 200, 225 }, { "Fishing", 1, 75 }, { "Riding", 75, 75 } } },
      { 80, { { "Alchemy", 450, 450 }, { "Skinning", 375, 375 }, { "Riding", 300, 300 } }, "Horde", "Troll", "DRUID" } }) do
      player(p[1], p[2], p[3], p[4], p[5])
      for _, c in ipairs(TR.cats) do
        for _, f in ipairs({ "all", "now", "later", "known" }) do
          NR.db.trainFilter = f
          GUI:ShowPanel("train", c.key)
          for _, t in ipairs({ GUI.npcLabel.text, GUI.status.text, GUI.dbInfo.text, GUI.detailSub.text }) do
            check("text " .. t, not t:find("tr_") and not t:find("%%[ds]"))
          end
          for _, e in ipairs(GUI.list) do
            GUI:SelectEntry(e.key)
            rows = rows + 1
            for _, t in ipairs({ GUI.detailName.text, GUI.detailSub.text, GUI.info1.text, GUI.info2.text, GUI.info3.text, text(GUI.sources) }) do
              if t:find("tr_") or t:find("%%[ds]") or t:find("%f[%a]nil%f[%A]") then check("text " .. t, false) end
            end
          end
        end
      end
    end
  end
  check("browsed", rows > 1000)
  NR.db.trainFilter = "all"

  -- polecenia
  for cmd, cat in pairs({ riding = "ride", mounts = "mount", mining = "mine2", ["first aid"] = "fa", alchemy = "alch", fishing = "fish" }) do
    NR:SlashCommand("train " .. cmd)
    check("command " .. cmd, GUI:Mode() == "train" and GUI.cat == cat)
  end
  NR:SlashCommand("train nonsense") NR:SlashCommand("mode train") NR:SlashCommand("nauka")
  GUI:ShowGather("herb") check("back to gathering", GUI:Mode() == "gather" and GUI.cat == "herb")
  GUI:SetMode("train") check("category remembered", GUI.cat == "fish")

  SKILLS, IsSpellKnown, SIDE, LEVELOFPLAYER, RACE, CLASS = saved, savedKnown, "Alliance", 20, "Human", "WARRIOR"
  GUI:SetMode("mine")
  WorldMapFrame.shown = false
end)

case("placeholder glyph", function()
  check("57231 is gone", NR.Data.R[57231] == nil and NR.Data.R[56994].c == 42897)
  -- zapisany wcześniej wpis niczego nie psuje
  NR.knownRecipes = NR.knownRecipes or {}
  NR.knownRecipes[57231] = true
  NR:SaveKnown() NR:LoadKnown()
  NR.GUI:ShowRecipe(57231) NR.GUI:ShowRecipe(56994)
  NR:PrintScan()
  local bare = 0
  for _, r in pairs(NR.Data.R) do
    local n = 0
    for k in pairs(r) do if k ~= "p" and k ~= "c" then n = n + 1 end end
    if n == 0 then bare = bare + 1 end
  end
  check("no other entry without any data", bare == 0)
end)

case("window", function()
  NR:SlashCommand("")
  NR:SlashCommand("scan")
  for sid in pairs(NR.Data.R) do if sid > 55000 and sid < 70000 then NR.GUI:ShowRecipe(sid) end end
  for _, m in ipairs(CHAT) do check("chat: " .. m, not m:lower():find("attempt to")) end
end)

print(checks .. " checks, " .. fails .. " failed")
FAILED = fails
