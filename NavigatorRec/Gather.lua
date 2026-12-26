-- NavigatorRec — zbieranie: zioła, żyły, wytapianie, skórowanie, zamki i lockboxy.
-- Podpowiada według umiejętności gracza, co da punkt i gdzie to znaleźć.
local addonName, ns = ...
local NR = ns
local D = NR.Data
local G = NavigatorRec_Gather

local Gather = {}
NR.Gather = Gather

local tinsert, sort, concat = table.insert, table.sort, table.concat
local format, floor, byte = string.format, math.floor, string.byte
local max, min = math.max, math.min

local HERB, MINING, LOCK, SKIN = 1, 2, 3, 4   -- rodzaje w GatherData.lua
local MINING_PROF = 10                        -- indeks Mining w Data.lua
local ICONS = "Interface\\Icons\\"

Gather.cats = {
  { key = "herb", kind = HERB, icon = ICONS .. "Trade_Herbalism" },
  { key = "mine", kind = MINING, icon = ICONS .. "Trade_Mining" },
  { key = "smelt", icon = ICONS .. "Spell_Fire_FlameBlades" },
  { key = "skin", icon = ICONS .. "INV_Misc_Pelt_Wolf_01" },
  { key = "lock", kind = LOCK, icon = ICONS .. "Spell_Nature_MoonKey" },
}
-- opis zakładki dla GUI.lua; filtry korzystają z tych samych czterech przycisków co receptury
Gather.filters = { all = "all", known = "points", unknown = "can", avail = "hard" }
Gather.prefix, Gather.filterDB, Gather.catDB, Gather.default = "ga_", "gatherFilter", "gatherCat", "herb"

local CAT = {}
for _, c in ipairs(Gather.cats) do CAT[c.key] = c end

-- Nazwy linii umiejętności w klientach enUS, deDE, frFR, esES i ruRU.
-- Mining rozpoznaje już NR:ScanSkills.
local SKILL_NAMES = {
  herb = { "Herbalism", "Kräuterkunde", "Herboristerie", "Herboristería", "Травничество" },
  skin = { "Skinning", "Kürschnerei", "Dépeçage", "Desuello", "Снятие шкур" },
  lock = { "Lockpicking", "Schlossknacken", "Crochetage", "Forzar cerraduras", "Взлом замков" },
  -- tylko dla zakładki „Nauka" (Train.lua)
  fish = { "Fishing", "Angeln", "Pêche", "Pesca", "Рыбная ловля" },
  ride = { "Riding", "Reiten", "Monte", "Equitación", "Верховая езда" },
}

-- ---------------------------------------------------------------------------
-- umiejętności gracza
-- ---------------------------------------------------------------------------

local skillKeys
function Gather:SkillKey(name)
  if not skillKeys then
    skillKeys = {}
    for key, names in pairs(SKILL_NAMES) do
      for _, n in ipairs(names) do skillKeys[NR:Normalize(n)] = key end
    end
  end
  return skillKeys[NR:Normalize(name)]
end

-- rank, rank z premiami (rasa, ulepszenia), maksimum; nil = brak umiejętności.
-- O wymaganiach decyduje poziom z premiami, o szansie na punkt — sam rank.
function Gather:Skill(cat)
  if cat == "smelt" then cat = "mine" end
  local s = NR.gatherSkills and NR.gatherSkills[cat]
  if s then return s.rank, s.rank + (s.bonus or 0), s.max end
  local rank = cat == "mine" and NR.skills and NR.skills[MINING_PROF]
  if rank then return rank, rank, NR.skillMax and NR.skillMax[MINING_PROF] end
end

-- "Your skill in Herbalism has increased to 96." — przy zwiniętej liście
-- umiejętności to jedyna wiadomość o nowym poziomie.
local skillPattern
function Gather:OnSkillMessage(msg)
  if type(msg) ~= "string" or type(ERR_SKILL_UP_SI) ~= "string" then return end
  if not skillPattern then
    local p = ERR_SKILL_UP_SI:gsub("%%%d?%$?s", "\1"):gsub("%%%d?%$?d", "\2")
    p = p:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")
    skillPattern = "^" .. p:gsub("\1", "(.+)"):gsub("\2", "(%%d+)")
  end
  local name, rank = msg:match(skillPattern)
  rank = tonumber(rank)
  if not rank then return end
  local key = self:SkillKey(name)
  if not key and NR:FindProfession(name) == MINING_PROF then
    key = "mine"
    if NR.skills then NR.skills[MINING_PROF] = rank end
  end
  local s = key and NR.gatherSkills and NR.gatherSkills[key]
  if s then
    s.rank = rank
    NR:RefreshAfterScan()
  end
end

-- ---------------------------------------------------------------------------
-- szansa na punkt
-- ---------------------------------------------------------------------------

-- 1 pomarańczowy, 2 żółty, 3 zielony, 4 szary (bez punktu), 5 za trudne, 0 brak umiejętności
local COLORS = {
  [0] = { 0.85, 0.85, 0.85 }, { 1, 0.5, 0.15 }, { 1, 0.9, 0.1 },
  { 0.25, 0.85, 0.25 }, { 0.62, 0.62, 0.62 }, { 1, 0.25, 0.25 },
}
local WEIGHT = { [0] = 1, 1, 0.75, 0.25, 0, 0 }

local function givesPoint(tier) return tier <= 3 end

-- Progi zbierania: wymagany poziom +25 żółty, +50 zielony, +100 szary.
local function tierOf(rank, total, req, y, g, z)
  if not rank then return 0 end
  if total < req then return 5 end
  if rank >= (z or req + 100) then return 4 end
  if rank >= (g or req + 50) then return 3 end
  if rank >= (y or req + 25) then return 2 end
  return 1
end

-- Skórowanie (także zbieranie ziół i rudy z mobów): wymagany poziom zależy od poziomu moba.
local function reqForLevel(l)
  if l < 10 then return 1 end
  if l < 20 then return max(1, (l - 10) * 10) end
  return l * 5
end

-- Mob bywa w kilku poziomach: liczy się najwyższy, z którym gracz sobie poradzi.
local function mobTier(m, rank, total)
  if not rank then return 0 end
  for l = m.h, m.l, -1 do
    local req = reqForLevel(l)
    if total >= req then return tierOf(rank, total, req == 1 and 0 or req) end
  end
  return 5
end

-- Waga do rankingu miejsc: elity dają podwójną szansę, a moby dużo silniejsze
-- od gracza są praktycznie nie do zdobycia.
local function mobWeight(m, tier)
  local w = min(1, WEIGHT[tier] * (m.e and 2 or 1))
  local level = UnitLevel and UnitLevel("player") or 0
  if level > 0 and m.l > level + 3 then w = w * 0.1 end
  return w
end

local function levelText(lo, hi)
  return lo == hi and tostring(lo) or lo .. "-" .. hi
end

-- ---------------------------------------------------------------------------
-- pozycje na listach
-- ---------------------------------------------------------------------------

local function instName(id) return NR:Plain(G.X[id] or ("#" .. id)) end

-- Przyjaznego strażnika nie da się okraść ani oskórować.
local function attackable(m)
  local side = UnitFactionGroup and UnitFactionGroup("player")
  local f = m.f or 0
  return not (side == "Alliance" and f == 1 or side == "Horde" and f == 2)
end

-- Strefy startowe drugiej frakcji: strażnicy i gracze, więc spadają na liście.
local HOME = {}
for side, names in pairs({
  Alliance = { "Elwynn Forest", "Dun Morogh", "Teldrassil", "Azuremyst Isle", "Bloodmyst Isle",
    "Westfall", "Loch Modan", "Darkshore" },
  Horde = { "Durotar", "Mulgore", "Tirisfal Glades", "Eversong Woods", "Ghostlands",
    "Silverpine Forest", "The Barrens" },
}) do
  for _, n in ipairs(names) do HOME[n] = side end
end
local function enemyZone(wid)
  local side = UnitFactionGroup and UnitFactionGroup("player")
  local home = wid and D.A[wid] and HOME[D.A[wid].n]
  if home and side and home ~= side then return home end
end
local function zoneWeight(wid) return enemyZone(wid) and 0.2 or 1 end

local entries
function Gather:Entries(cat)
  if entries then return entries[cat] end
  entries = { herb = {}, mine = {}, smelt = {}, skin = {}, lock = {} }
  self.byKey, self.itemEntry = {}, {}
  local function add(c, e)
    e.cat = c
    tinsert(entries[c], e)
    self.byKey[e.key] = e
    return e
  end
  local kindCat = { [HERB] = "herb", [MINING] = "mine", [LOCK] = "lock" }

  for i, o in ipairs(G.O) do
    local item = o.i and o.i[1]
    local e = add(kindCat[o.k], { key = "o" .. i, o = o, name = o.n, req = o.r, src = o,
      item = o.k ~= LOCK and item or nil })
    if o.k ~= LOCK and item and o.p and not self.itemEntry[item] then self.itemEntry[item] = e end
  end
  for i, b in ipairs(G.B) do
    add("lock", { key = "b" .. i, b = b, req = b.r, item = b.i })
  end
  local zones = {}
  for i, m in ipairs(G.M) do
    if m.s == HERB or m.s == MINING then
      add(kindCat[m.s], { key = "m" .. i, m = m, name = m.n, req = reqForLevel(m.l), src = m,
        item = m.i and m.i[1] })
    elseif m.s == SKIN then
      local function put(id, inst, count)
        local key = (inst and "x" or "z") .. id
        local z = zones[key]
        if not z then
          z = add("skin", { key = key, wid = not inst and id or nil, inst = inst and id or nil, mobs = {} })
          zones[key] = z
        end
        tinsert(z.mobs, { m = m, n = count })
      end
      for wid, n in pairs(m.c or {}) do put(wid, false, n) end
      for map, n in pairs(m.x or {}) do put(map, true, n) end
    end
  end
  -- poziomy strefy bez skrajnych 5% (krytery, pojedyncze bossy)
  for _, z in pairs(zones) do
    sort(z.mobs, function(a, b)
      if a.m.l ~= b.m.l then return a.m.l < b.m.l end
      return a.m.n < b.m.n
    end)
    local all, sum = 0, 0
    for _, x in ipairs(z.mobs) do all = all + x.n end
    for _, x in ipairs(z.mobs) do
      sum = sum + x.n
      if not z.lo and sum >= all * 0.05 then z.lo = x.m.l end
      if sum - x.n <= all * 0.95 then z.hi = max(z.hi or 0, x.m.h) end
    end
  end
  for _, sid in ipairs(NR.idx.profRecipes[MINING_PROF] or {}) do
    local r = D.R[sid]
    -- brak poziomu w bazie: z profesją od razu, inaczej liczy się pierwszy próg
    add("smelt", { key = "s" .. sid, sid = sid, req = r.s or not r.b and r.y or 1, item = r.c })
  end
  return entries[cat]
end

function Gather:CatName(cat) return NR:T("ga_" .. cat) end
function Gather:CatIcon(cat) return CAT[cat].icon end
function Gather:CatCount(cat)
  local rank, _, cap = self:Skill(cat)
  return rank and rank .. "/" .. (cap or "?") or "-"
end

function Gather:Name(e)
  if e.sid then return NR:GetRecipeName(e.sid) end
  if e.b then return NR:GetItemName(e.b.i) end
  if e.wid then return NR:GetZoneName(e.wid) end
  if e.inst then return instName(e.inst) end
  return NR:Plain(e.name)
end

function Gather:Tier(e)
  local rank, total = self:Skill(e.cat)
  if e.sid then
    local r = D.R[e.sid]
    return tierOf(rank, total, e.req, r.y, r.g, r.z)
  end
  if e.m then return mobTier(e.m, rank, total) end
  if e.mobs then
    -- strefa: kolor najlepszych mobów, które stanowią choć piątą część zdobyczy
    local counts, all = {}, 0
    for _, x in ipairs(e.mobs) do
      if attackable(x.m) then
        local t = mobTier(x.m, rank, total)
        counts[t] = (counts[t] or 0) + x.n
        all = all + x.n
      end
    end
    local sum = 0
    for _, t in ipairs({ 1, 2, 3 }) do
      sum = sum + (counts[t] or 0)
      if sum >= max(1, all * 0.2) then return t end
    end
    if sum > 0 then return 3 end
    return counts[0] and 0 or counts[4] and 4 or 5
  end
  return tierOf(rank, total, e.req, nil, nil, nil)
end

-- Kolejność w „Daje punkty": najpierw duża szansa, potem to, co łatwo znaleźć.
local function score(e, tier)
  if e.mobs then
    local rank, total = Gather:Skill("skin")
    local sum, n = 0, 0
    for _, x in ipairs(e.mobs) do
      local t = mobTier(x.m, rank, total)
      if attackable(x.m) and t ~= 5 then
        n = n + x.n
        sum = sum + x.n * mobWeight(x.m, t)
      end
    end
    -- liczba zdobyczy razy średnia szansa: słaba szansa nie nadrabia ilością
    sum = n > 0 and sum * sum / n * zoneWeight(e.wid) or 0
    return e.inst and sum - 1e6 or sum
  end
  local v = WEIGHT[tier] * 1000 + e.req
  if e.src and not e.src.p then v = v - 5000 end            -- tylko w instancjach
  if e.o and (e.o.w or e.o.d or e.o.q) then v = v - 2000 end -- rzadkie, drzwi, zadania
  if e.m then v = v - 1500 end
  if e.b and not e.b.t then v = v - 1500 end                -- losowy łup, nie do zaplanowania
  if e.sid and not NR:IsKnown(e.sid) then v = v - 1500 end
  return v
end

function Gather:List(cat, filter, search, byName)
  local out = {}
  for _, e in ipairs(self:Entries(cat)) do
    local tier = self:Tier(e)
    local ok = filter == "all" or tier == 0
      or (filter == "points" and givesPoint(tier))
      or (filter == "can" and tier <= 4)
      or (filter == "hard" and tier == 5)
    if ok and search ~= "" then
      ok = NR:Normalize(self:Name(e)):find(search, 1, true)
        or (e.item and NR:Normalize(NR:GetItemName(e.item)):find(search, 1, true))
      if not ok and e.mobs then
        for _, x in ipairs(e.mobs) do
          if NR:Normalize(x.m.n):find(search, 1, true) then ok = true break end
        end
      end
    end
    if ok then
      e.tier, e.score, e.label = tier, score(e, tier), self:Name(e)
      tinsert(out, e)
    end
  end
  local ranked = filter == "points" and self:Skill(cat)
  sort(out, function(a, b)
    if not byName then
      if ranked then
        if a.score ~= b.score then return a.score > b.score end
      else
        local ra, rb = a.req or a.lo, b.req or b.lo
        if ra ~= rb then return ra < rb end
      end
    end
    if a.label ~= b.label then return a.label < b.label end
    return a.key < b.key
  end)
  return out
end

function Gather:Icon(e)
  local item = e.item
  if not item and e.mobs and e.mobs[1].m.i then item = e.mobs[1].m.i[1] end
  return item and NR:GetItemIcon(item) or CAT[e.cat].icon
end

function Gather:FillRow(row, e)
  row.icon:SetTexture(self:Icon(e))
  local name, note = e.label, nil
  if e.o then
    note = e.o.d and "ga_door" or e.o.q and "ga_quest" or e.o.w and "ga_rare" or not e.o.p and "ga_inst"
  elseif e.b then
    note = e.b.t and "ga_steal" or e.b.f and "ga_fish" or "ga_drop"
  elseif e.m then
    note = "ga_mob"
  elseif e.inst then
    note = "ga_inst"
  elseif enemyZone(e.wid) then
    note = "ga_" .. enemyZone(e.wid)
  end
  if note then name = name .. " (" .. NR:T(note) .. ")" end
  NR:FitText(row.name, name, 245, 44)
  row.name:SetTextColor(1, 1, 1)
  local c = COLORS[e.tier]
  row.skill:SetText(e.mobs and levelText(e.lo, e.hi) or tostring(e.req))
  row.skill:SetTextColor(c[1], c[2], c[3])
  if e.sid and NR:IsKnown(e.sid) then row.known:Show() else row.known:Hide() end
end

-- ---------------------------------------------------------------------------
-- szczegóły
-- ---------------------------------------------------------------------------

local GOLD, WHITE, DIM = { 1, 0.82, 0 }, { 0.95, 0.95, 0.95 }, { 0.65, 0.65, 0.65 }

local function header(out, key, ...)
  tinsert(out, { kind = "header", text = NR:T(key, ...), color = GOLD, icon = false })
end

local function itemRows(out, list)
  for i = 1, #(list or {}), 2 do
    local r, g, b = NR:QualityColor(NR:GetItemQuality(list[i]))
    tinsert(out, { kind = "item", color = { r, g, b }, icon = NR:GetItemIcon(list[i]),
      text = NR:GetItemName(list[i]) .. " - " .. format(NR:T("chance_fmt"), tostring(list[i + 1])) })
  end
end

local function countPoints(src, wid)
  return src.c and src.c[wid] or #src.p[wid] / 3
end

local function tierLine(total, req, tier)
  if tier == 0 then return NR:T("ga_no_skill") end
  if tier == 5 then return NR:T("ga_tier5", req - total) end
  return NR:T("ga_tier" .. tier)
end

local function thresholds(s, y, g, z)
  return NR:T("difficulty") .. " |cffff7f26" .. s .. "|r / |cffffe61a" .. y ..
    "|r / |cff40d940" .. g .. "|r / |cff9d9d9d" .. z .. "|r"
end

-- Wiersze stref dla obiektu albo moba: klik pokazuje jego punkty na mapie.
local function placeRows(out, e, src)
  local zones = {}
  for wid in pairs(src.p or {}) do
    tinsert(zones, { wid = wid, n = countPoints(src, wid), name = NR:GetZoneName(wid) })
  end
  sort(zones, function(a, b)
    if a.n ~= b.n then return a.n > b.n end
    return a.name < b.name
  end)
  for _, z in ipairs(zones) do
    tinsert(out, { kind = "zone", icon = ICONS .. "INV_Misc_Map_01", color = WHITE,
      text = z.name .. " - " .. NR:T(src.l and "ga_mobs" or "ga_points", z.n),
      wid = z.wid, layer = Gather:Layer(Gather:Name(e), { { src = src, e = e } }) })
  end
  local inst = {}
  for map, n in pairs(src.x or {}) do tinsert(inst, instName(map) .. " - " .. NR:T("ga_inst_n", n)) end
  sort(inst)
  for _, t in ipairs(inst) do
    tinsert(out, { kind = "inst", icon = ICONS .. "INV_Misc_Key_03", color = DIM, text = t })
  end
end

local function boxSources(out, e)
  local b = e.b
  if b.t then
    -- moby z tym lockboxem w kieszeni, zebrane według stref
    local zones, best = {}, {}
    for _, m in ipairs(G.M) do
      local chance
      for i = 1, #(m.j or {}), 2 do
        if m.j[i] == b.i then chance = m.j[i + 1] end
      end
      if chance and attackable(m) then
        for wid, n in pairs(m.c or {}) do
          local z = zones[wid]
          if not z then
            z = { wid = wid, n = 0, sum = 0, w = 0, lo = m.l, hi = m.h, list = {}, name = NR:GetZoneName(wid) }
            zones[wid] = z
            tinsert(best, z)
          end
          z.n, z.sum = z.n + n, z.sum + n * chance
          z.w = z.w + n * chance * mobWeight(m, 1) * zoneWeight(wid)
          z.lo, z.hi = min(z.lo, m.l), max(z.hi, m.h)
          tinsert(z.list, { src = m, e = e, chance = chance })
        end
      end
    end
    sort(best, function(x, y)
      if x.w ~= y.w then return x.w > y.w end
      return x.name < y.name
    end)
    header(out, "ga_h_steal")
    for _, z in ipairs(best) do
      tinsert(out, { kind = "zone", icon = ICONS .. "INV_Misc_Bag_11", color = WHITE, wid = z.wid,
        text = NR:T("ga_steal_row", z.name, levelText(z.lo, z.hi), z.n, floor(z.sum / z.n + 0.5)),
        layer = Gather:Layer(Gather:Name(e), z.list) })
    end
  end
  if b.l or b.f then
    header(out, "ga_h_other")
    if b.l then tinsert(out, { kind = "info", color = WHITE, icon = false, text = NR:T("ga_drop_row", levelText(b.l, b.h)) }) end
    if b.f then tinsert(out, { kind = "info", color = WHITE, icon = false, text = NR:T("ga_fish_row") }) end
  end
  header(out, "ga_h_content")
  if b.c then
    itemRows(out, b.c)
  else
    tinsert(out, { kind = "info", color = DIM, icon = false, text = NR:T("ga_random") })
  end
end

local function zoneSources(out, e)
  local rank, total = Gather:Skill("skin")
  local list, layer, loot, sum = {}, {}, {}, 0
  for _, x in ipairs(e.mobs) do
    if attackable(x.m) then
      local t = mobTier(x.m, rank, total)
      tinsert(list, { x = x, t = t, w = x.n * mobWeight(x.m, t) })
      if givesPoint(t) then tinsert(layer, { src = x.m, e = e }) end
      -- co się dostanie: z mobów, które gracz w ogóle oskóruje
      if t ~= 5 then
        sum = sum + x.n
        for i = 1, #(x.m.i or {}), 2 do
          local id = x.m.i[i]
          loot[id] = (loot[id] or 0) + x.m.i[i + 1] * x.n
        end
      end
    end
  end
  sort(list, function(a, b)
    if a.w ~= b.w then return a.w > b.w end
    if a.t ~= b.t then return a.t < b.t end
    return a.x.m.n < b.x.m.n
  end)
  if e.wid and #layer > 0 then
    tinsert(out, { kind = "zone", icon = ICONS .. "INV_Misc_Map_01", color = GOLD, wid = e.wid,
      text = NR:T("ga_show_all"), layer = Gather:Layer(Gather:Name(e), layer) })
  end
  local items = {}
  for id, v in pairs(loot) do
    local c = floor(v / sum + 0.5)
    if c >= 1 then tinsert(items, { id, c }) end
  end
  sort(items, function(a, b)
    if a[2] ~= b[2] then return a[2] > b[2] end
    return a[1] < b[1]
  end)
  if #items > 0 then header(out, "ga_h_loot") end
  for i = 1, min(#items, 6) do itemRows(out, items[i]) end
  header(out, "ga_h_mobs")
  for _, l in ipairs(list) do
    local m = l.x.m
    tinsert(out, { kind = "zone", icon = m.i and NR:GetItemIcon(m.i[1]) or CAT.skin.icon, color = COLORS[l.t],
      text = NR:T("ga_mob_row", NR:Plain(m.n) .. (m.e and " (elite)" or ""), levelText(m.l, m.h), l.x.n),
      wid = e.wid, layer = e.wid and Gather:Layer(NR:Plain(m.n), { { src = m, e = e } }) })
  end
end

-- Wszystko, czego potrzebuje prawy panel okna.
function Gather:Details(e)
  local rank, total = self:Skill(e.cat)
  local tier = self:Tier(e)
  local out = {}
  local d = { name = self:Name(e), icon = self:Icon(e), color = COLORS[tier], sources = out,
    info1 = "", info2 = "", info3 = "", item = e.item }
  d.sub = tierLine(total, e.req or 0, tier)
  if e.req then
    d.info1 = NR:T("req_skill", e.req) .. (rank and "   " .. NR:T("ga_you_have", total) or "")
  end

  if e.sid then
    local r = D.R[e.sid]
    d.sub = d.sub .. "   |   " .. NR:T(NR:IsKnown(e.sid) and "known" or "unknown")
    if r.y and r.g and r.z then d.info2 = thresholds(e.req, r.y, r.g, r.z) end
    header(out, "ga_h_reagents")
    local re = G.S[e.sid] or {}
    for i = 1, #re, 2 do
      local node = self.itemEntry[re[i]]
      tinsert(out, { kind = "item", icon = NR:GetItemIcon(re[i]), color = WHITE, go = node,
        text = re[i + 1] .. "x " .. NR:GetItemName(re[i]) .. (node and "  >" or "") })
    end
    header(out, "ga_h_learn")
    for _, s in ipairs(NR.GUI:BuildSources(e.sid)) do
      s.sid = e.sid
      tinsert(out, s)
    end
    return d
  end

  if e.mobs then
    if tier == 5 then d.sub = NR:T("ga_zone5") end
    d.info1 = NR:T("ga_zone_levels", levelText(e.lo, e.hi))
    d.info2 = NR:T("ga_skin_rule")
    if rank then d.info3 = NR:T("ga_skin_max", total < 100 and floor(total / 10) + 10 or floor(total / 5)) end
    zoneSources(out, e)
    return d
  end

  if e.m then
    d.info2 = NR:T("ga_mob_info", levelText(e.m.l, e.m.h))
  else
    d.info2 = thresholds(e.req, e.req + 25, e.req + 50, e.req + 100)
  end
  if e.b then
    boxSources(out, e)
    return d
  end
  if e.o then
    d.info3 = e.o.w and NR:T("ga_rare_info") or e.o.d and NR:T("ga_door_info")
      or e.o.q and NR:T("ga_quest_info") or ""
  end
  if e.src.i then
    header(out, "ga_h_loot")
    itemRows(out, e.src.i)
  end
  header(out, "ga_h_where")
  placeRows(out, e, e.src)
  return d
end

-- ---------------------------------------------------------------------------
-- warstwa na mapie
-- ---------------------------------------------------------------------------

local layerID = 0
function Gather:Layer(title, list)
  layerID = layerID + 1
  return { id = layerID, title = title, list = list }
end

-- Wszystko z danej umiejętności, co daje punkty (albo podana lista pozycji).
function Gather:CategoryLayer(cat, list)
  local layer = self:Layer(NR:T("ga_" .. cat), {})
  layer.cat = cat
  local seen = {}
  local rank, total = self:Skill(cat)
  for _, e in ipairs(list or self:List(cat, "points", "", false)) do
    if e.src and e.src.p then
      tinsert(layer.list, { src = e.src, e = e })
    elseif e.wid then
      for _, x in ipairs(e.mobs) do
        if not seen[x.m] and attackable(x.m) and givesPoint(mobTier(x.m, rank, total)) then
          seen[x.m] = true
          tinsert(layer.list, { src = x.m, e = e })
        end
      end
    end
  end
  return layer
end

local decoded = setmetatable({}, { __mode = "k" })
local digit
-- Punkty { x, y, x, y, ... } w procentach mapy.
function Gather:Points(src, wid)
  local s = src.p and src.p[wid]
  if not s then return nil end
  local byZone = decoded[src]
  if not byZone then byZone = {}; decoded[src] = byZone end
  local pts = byZone[wid]
  if pts then return pts end
  if not digit then
    digit = {}
    for i = 1, #G.DIGITS do digit[byte(G.DIGITS, i)] = i - 1 end
  end
  pts = {}
  for i = 1, #s, 3 do
    local a, b, c = byte(s, i, i + 2)
    local v = digit[a] * 8100 + digit[b] * 90 + digit[c]
    tinsert(pts, floor(v / 853) / 8.52)
    tinsert(pts, v % 853 / 8.52)
  end
  byZone[wid] = pts
  return pts
end

-- Piny warstwy na mapie `wid`; ponad `limit` punkty są równomiernie przerzedzane.
function Gather:Pins(layer, wid, limit)
  local all = {}
  for _, l in ipairs(layer.list) do
    local pts = self:Points(l.src, wid)
    if pts then
      local tier, rank, total = nil, self:Skill(l.e.cat)
      if l.src.l and not l.e.b then
        tier = mobTier(l.src, rank, total)
      else
        tier = tierOf(rank, total, l.e.req)
      end
      for i = 1, #pts, 2 do
        tinsert(all, { x = pts[i], y = pts[i + 1], l = l, tier = tier, color = COLORS[tier] })
      end
    end
  end
  if #all <= limit then return all, #all end
  local out = {}
  for i = 0, limit - 1 do out[i + 1] = all[floor(i * #all / limit) + 1] end
  return out, #all
end

-- Strefa do pokazania: ta, w której stoi gracz, a gdy tam nic nie ma — najbogatsza.
function Gather:BestZone(layer)
  local count = {}
  for _, l in ipairs(layer.list) do
    for wid in pairs(l.src.p or {}) do count[wid] = (count[wid] or 0) + countPoints(l.src, wid) end
  end
  if NR.playerAreaID and count[NR.playerAreaID] then return NR.playerAreaID end
  local best
  for wid, n in pairs(count) do
    if not best or n > count[best] or (n == count[best] and wid < best) then best = wid end
  end
  return best
end

function Gather:ShowOnMap(layer, wid)
  wid = wid or self:BestZone(layer)
  if not wid then
    NR:Print(NR:T("ga_nothing"))
    return false
  end
  NR.layer = layer
  if NR.GUI then NR.GUI:Hide() end
  NR.Map:ShowArea(wid, 0)
  return true
end

function Gather:ClearLayer()
  NR.layer = nil
  if NR.Map then NR.Map:Update() end
end

-- Przycisk na mapie: kolejne umiejętności gracza, potem wyłączone.
function Gather:CycleLayer()
  local order = {}
  for _, cat in ipairs({ "herb", "mine", "skin", "lock" }) do
    if self:Skill(cat) then tinsert(order, cat) end
  end
  if #order == 0 then
    NR:Print(NR:T("ga_no_skills"))
    return
  end
  local at = 0
  for i, cat in ipairs(order) do
    if NR.layer and NR.layer.cat == cat then at = i end
  end
  local nextCat = order[at + 1]
  NR.layer = nextCat and self:CategoryLayer(nextCat) or nil
  NR.Map:Update()
end

function Gather:PinTip(tip, pin)
  local p = pin.data
  local src, e = p.l.src, p.l.e
  tip:AddLine(NR:Plain(src.n) .. (src.e and " (elite)" or ""), 1, 0.82, 0)
  if src.l then tip:AddLine(NR:T("ga_zone_levels", levelText(src.l, src.h)), 0.8, 0.8, 0.8) end
  if e.b then
    tip:AddLine(NR:T("ga_pin_steal", self:Name(e), tostring(p.l.chance)), 0.6, 0.8, 1)
  end
  local _, total = self:Skill(e.cat)
  local req = src.l and not e.b and reqForLevel(src.l) or e.req
  tip:AddLine(NR:T("req_skill", req), 0.9, 0.9, 0.9)
  tip:AddLine(tierLine(total, req, p.tier), p.color[1], p.color[2], p.color[3])
  if not e.b and src.i then
    local names = {}
    for i = 1, min(#src.i, 8), 2 do tinsert(names, NR:GetItemName(src.i[i])) end
    tip:AddLine(concat(names, ", "), 0.7, 0.9, 1)
  end
end

-- ---------------------------------------------------------------------------
-- start i polecenia
-- ---------------------------------------------------------------------------

-- Podsumowanie nad listą oraz ostrzeżenie, gdy ranga nie pozwala zdobyć punktu.
function Gather:Summary(cat)
  local rank, total, cap = self:Skill(cat)
  local name = NR:T("ga_" .. cat)
  if not rank then return NR:T("ga_none", name), nil end
  local text = name .. ": " .. rank .. "/" .. (cap or "?")
  if total > rank then text = text .. " (+" .. total - rank .. ")" end
  if cap and cap > 0 and rank >= cap and cap < 450 then
    return text, NR:T(cat == "lock" and "ga_cap_lock" or "ga_cap")
  end
  return text, nil
end

local ALIASES = {
  herb = "herb", herbalism = "herb", ziola = "herb",
  mine = "mine", mining = "mine", gornictwo = "mine", zyly = "mine",
  smelt = "smelt", smelting = "smelt", wytapianie = "smelt",
  skin = "skin", skinning = "skin", skorowanie = "skin", skory = "skin",
  lock = "lock", lockpicking = "lock", zamki = "lock", lockbox = "lock",
}

-- /nr gather [kategoria] [map]
function Gather:Command(rest)
  local text = NR:Normalize(rest or "")
  local cat = ALIASES[text:match("^(%S+)") or ""]
  if cat and text:find(" mapa?$") then
    self:ShowOnMap(self:CategoryLayer(cat))
  elseif NR.GUI then
    NR.GUI:ShowGather(cat)
  end
end

function Gather:Init()
  if self.inited or not G then return end
  self.inited = true
  -- nazwy i jakość przedmiotów, których klient nie ma jeszcze w pamięci
  for id, it in pairs(G.I) do
    if not D.I[id] then D.I[id] = it end
  end
end
