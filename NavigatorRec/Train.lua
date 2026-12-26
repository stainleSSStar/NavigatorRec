-- NavigatorRec — nauka: progi wszystkich profesji, Riding i wierzchowce.
-- Kiedy (poziom postaci, skill), za ile i u kogo można zrobić następny krok.
local addonName, ns = ...
local NR = ns
local D = NR.Data
local T = NavigatorRec_Train

local Train = {}
NR.Train = Train

local tinsert, sort, concat = table.insert, table.sort, table.concat
local format, max = string.format, math.max
local ICONS = "Interface\\Icons\\"
local COLD = 5                         -- piąta pozycja Riding: Cold Weather Flying
local RIDE_STEP = { 60, 100, 150, 280 }

-- Kolejność w lewej kolumnie. `line`: linia umiejętności, po niej łączymy z D.P.
Train.cats = {
  { key = "mine", icon = ICONS .. "INV_Misc_Book_09" },
  { key = "all", icon = ICONS .. "INV_Misc_Map_01" },
  { key = "ride", icon = ICONS .. "Ability_Mount_RidingHorse" },
  { key = "mount", icon = ICONS .. "Ability_Mount_Gryphon_01" },
  { key = "alch", line = 171, primary = true }, { key = "bs", line = 164, primary = true },
  { key = "ench", line = 333, primary = true }, { key = "eng", line = 202, primary = true },
  { key = "insc", line = 773, primary = true }, { key = "jc", line = 755, primary = true },
  { key = "lw", line = 165, primary = true }, { key = "tail", line = 197, primary = true },
  { key = "herb", icon = ICONS .. "Trade_Herbalism", primary = true },
  { key = "mine2", data = "mine", line = 186, primary = true },
  { key = "skin", icon = ICONS .. "INV_Misc_Pelt_Wolf_01", primary = true },
  { key = "cook", line = 185 }, { key = "fa", line = 129 },
  { key = "fish", icon = ICONS .. "Trade_Fishing" },
}
Train.filters = { all = "all", known = "now", unknown = "later", avail = "known" }
Train.prefix, Train.filterDB, Train.catDB, Train.default = "tr_", "trainFilter", "trainCat", "mine"

local CAT = {}
for _, c in ipairs(Train.cats) do
  CAT[c.key] = c
  for pi, p in pairs(D.P) do
    if c.line and p.l == c.line then c.prof = pi end
  end
end

-- ---------------------------------------------------------------------------
-- co gracz już umie
-- ---------------------------------------------------------------------------

local function knowsSpell(id)
  if NR.knownSpells and NR.knownSpells[id] then return true end
  if not IsSpellKnown then return false end
  local ok, known = pcall(IsSpellKnown, id)
  return ok and known and known ~= 0 and true or false
end

-- skill, maksimum; 0, 0 = nie ma; nil = profesja jest, ale poziomu nie znamy
function Train:Skill(key)
  local c = CAT[key]
  if key == "ride" then
    local s = NR.gatherSkills and NR.gatherSkills.ride
    local top = s and s.rank or 0
    for i = 1, 4 do
      if knowsSpell(T.R.ride[i].s) then top = max(top, i * 75) end
    end
    return top, top
  end
  if c.prof then
    local rank = NR.skills and NR.skills[c.prof]
    local cap = NR.skillMax and NR.skillMax[c.prof] or 0
    if rank and cap > 0 then return rank, cap end
    if rank or NR.myProfs and NR.myProfs[c.prof] then return nil end
    return 0, 0
  end
  local s = NR.gatherSkills and NR.gatherSkills[key]
  if s then return s.rank, max(s.max or 0, 75) end
  return 0, 0
end

local function level() return UnitLevel and UnitLevel("player") or 0 end
local function side()
  local f = UnitFactionGroup and UnitFactionGroup("player")
  return f == "Alliance" and 1 or f == "Horde" and 2 or nil
end

local RACES = { Human = 1, Orc = 2, Dwarf = 4, NightElf = 8, Scourge = 16, Tauren = 32,
  Gnome = 64, Troll = 128, BloodElf = 512, Draenei = 1024 }
local function race()
  local _, r = UnitRace("player")
  return RACES[r] or 0
end
local function class()
  local _, c = UnitClass("player")
  return c
end

-- Dwie główne profesje to limit: trzeciej trener nie nauczy.
local function primaries()
  local n = 0
  for _, c in ipairs(Train.cats) do
    if c.primary then
      local _, cap = Train:Skill(c.key)
      if cap ~= 0 then n = n + 1 end
    end
  end
  return n
end

-- Nastawienie frakcji (1-8) z panelu reputacji; nil, gdy jej tam nie widać.
local function standing(id)
  if not GetNumFactions or not GetFactionInfo then return nil end
  local want = NR:Normalize(D.F[id])
  for i = 1, GetNumFactions() or 0 do
    local name, _, rank = GetFactionInfo(i)
    if name and NR:Normalize(name) == want then return rank end
  end
end

local mounts   -- zaklęcia posiadanych wierzchowców, odczytywane raz na odświeżenie listy
local function scanMounts()
  mounts = {}
  if not (GetNumCompanions and GetCompanionInfo) then return end
  for i = 1, GetNumCompanions("MOUNT") or 0 do
    local _, _, spell = GetCompanionInfo("MOUNT", i)
    if spell then mounts[spell] = true end
  end
end

-- ---------------------------------------------------------------------------
-- pozycje i ich stan
-- ---------------------------------------------------------------------------

local entries
function Train:Entries()
  if entries then return entries end
  entries, self.byKey = {}, {}
  local function add(e)
    self.byKey[e.key] = e
    tinsert(entries, e)
  end
  for _, c in ipairs(self.cats) do
    for r, d in ipairs(T.R[c.data or c.key ~= "mine" and c.key] or {}) do
      add({ key = c.key .. r, cat = c.key, r = r, d = d, from = r == COLD and c.key == "ride" and 225 or (r - 1) * 75,
        to = r * 75, cold = c.key == "ride" and r == COLD })
    end
  end
  for _, v in ipairs(T.V) do
    add({ key = "v" .. v.i, cat = "mount", v = v, d = v, item = v.i })
  end
  return entries
end

-- 1 zna, 2 może teraz, 3 za niski skill, 4 za niski poziom, 5 najpierw niższa ranga,
-- 6 reputacja, 7 limit dwóch głównych profesji, 0 brak danych
local COLORS = {
  [0] = { 0.85, 0.85, 0.85 }, { 0.62, 0.62, 0.62 }, { 0.25, 0.9, 0.25 }, { 1, 0.9, 0.1 },
  { 1, 0.25, 0.25 }, { 0.62, 0.62, 0.62 }, { 1, 0.5, 0.15 }, { 0.62, 0.62, 0.62 },
}

-- Stan oraz lista powodów, dla których jeszcze nie teraz.
function Train:State(e)
  local d, why = e.d, {}
  local lvl = level()
  local rank, cap = self:Skill(e.v and "ride" or e.cat)
  if e.v then
    if not mounts then scanMounts() end
    if mounts[d.s] then return 1, why end
    if rank < d.q then tinsert(why, NR:T("tr_need_ride", d.q, rank)) end
    if lvl < d.l then tinsert(why, NR:T("tr_need_level", d.l, lvl)) end
    local state = rank < d.q and 3 or lvl < d.l and 4 or 2
    if d.g and d.e ~= race() then
      local st = standing(d.g)
      if not st or st < d.h then
        tinsert(why, NR:T("rep_req", NR:FactionName(d.g), NR:StandingName(d.g, d.h)))
        if state == 2 then state = 6 end
      end
    end
    return state, why
  end
  if e.cold then
    if knowsSpell(d.s) then return 1, why end
  elseif not rank then
    return 0, why
  elseif cap >= e.to then
    return 1, why
  end
  if lvl < d.l then tinsert(why, NR:T("tr_need_level", d.l, lvl)) end
  if e.r > 1 and cap < e.from then
    tinsert(why, NR:T("tr_need_prev", self:RankName(e.cold and 3 or e.r - 1)))
    return 5, why
  end
  if e.r == 1 and CAT[e.cat].primary and primaries() >= 2 then
    tinsert(why, NR:T("tr_need_slot"))
    return 7, why
  end
  if rank < d.q then tinsert(why, NR:T("tr_need_skill", d.q, rank)) end
  return lvl < d.l and 4 or rank < d.q and 3 or 2, why
end

-- Wierzchowiec, którego ta postać nigdy nie kupi, nie trafia na listę.
local function usable(v)
  local mine, c = race(), class()
  if v.f and side() and v.f ~= side() then return false end
  if v.k == 2 and c ~= "PALADIN" or v.k == 32 and c ~= "DEATHKNIGHT" then return false end
  return not (v.r and v.r ~= mine or v.o and v.o == mine)
end

function Train:RankName(r) return NR:T("tr_rank" .. r) end

function Train:CatName(key)
  local c = CAT[key]
  return c.prof and NR:GetProfessionName(c.prof) or NR:T("tr_" .. key)
end

function Train:CatIcon(key)
  local c = CAT[key]
  return c.prof and NR:GetProfessionIcon(c.prof) or c.icon
end

function Train:CatCount(key)
  if key == "mine" or key == "all" or key == "mount" then return "" end
  local rank, cap = self:Skill(key)
  if not rank then return "?" end
  if cap == 0 then return "-" end
  return key == "ride" and tostring(cap) or rank .. "/" .. cap
end

function Train:Name(e)
  if e.v then return NR:GetItemName(e.v.i) end
  if e.cold then return "Cold Weather Flying" end
  if e.cat == "ride" then return self:CatName("ride") .. ": " .. self:RankName(e.r) .. " (" .. e.to .. ")" end
  return self:CatName(e.cat) .. ": " .. self:RankName(e.r) .. ", " .. e.from .. " -> " .. e.to
end

local function matches(filter, state)
  if filter == "now" then return state == 2 end
  if filter == "known" then return state == 1 end
  if filter == "later" then return state ~= 1 and state ~= 2 end
  return true
end

function Train:List(cat, filter, search, byName)
  local out = {}
  mounts = nil
  for _, e in ipairs(self:Entries()) do
    local ok = e.cat == cat or cat == "all" and not e.v
    if cat == "mine" and not e.v then
      local _, cap = self:Skill(e.cat)
      ok = e.cat == "ride" or cap ~= 0
    end
    if ok and e.v then ok = usable(e.v) end
    if ok then
      e.state = self:State(e)
      e.label = self:Name(e)
      if matches(filter, e.state) and (search == "" or NR:Normalize(e.label):find(search, 1, true)) then
        tinsert(out, e)
      end
    end
  end
  sort(out, function(a, b)
    if not byName then
      if a.d.l ~= b.d.l then return a.d.l < b.d.l end
      if a.d.q ~= b.d.q then return a.d.q < b.d.q end
    end
    if a.label ~= b.label then return a.label < b.label end
    return a.key < b.key
  end)
  return out
end

function Train:Icon(e)
  if e.v then return NR:GetItemIcon(e.v.i) or CAT.mount.icon end
  if e.cold then return ICONS .. "Spell_Frost_ArcticWinds" end
  return self:CatIcon(e.cat)
end

function Train:FillRow(row, e)
  row.icon:SetTexture(self:Icon(e))
  NR:FitText(row.name, e.label, 245, 52)
  if e.v then
    row.name:SetTextColor(NR:QualityColor(NR:GetItemQuality(e.v.i)))
  else
    row.name:SetTextColor(1, 1, 1)
  end
  local c = COLORS[e.state]
  row.skill:SetText(tostring(max(1, e.d.l)))
  row.skill:SetTextColor(c[1], c[2], c[3])
  if e.state == 1 then row.known:Show() else row.known:Hide() end
end

-- ---------------------------------------------------------------------------
-- szczegóły
-- ---------------------------------------------------------------------------

local GOLD, WHITE, DIM = { 1, 0.82, 0 }, { 0.95, 0.95, 0.95 }, { 0.65, 0.65, 0.65 }

local function info(out, text, color, icon)
  tinsert(out, { kind = "info", text = text, color = color or WHITE, icon = icon or false })
end
local function header(out, key, ...)
  tinsert(out, { kind = "header", text = NR:T(key, ...), color = GOLD, icon = false })
end

-- Miejsce NPC: strefa gracza, jeśli tam jest, inaczej pierwsza znana.
local function spotOf(n)
  for _, s in ipairs(n.sp) do
    if s.a == NR.playerAreaID then return s end
  end
  return n.sp[1]
end

local function price(d)
  local parts = {}
  if d.m then tinsert(parts, NR:FormatMoney(d.m)) end
  if d.c then
    for _, p in ipairs(d.c.i or {}) do tinsert(parts, p[2] .. "x " .. NR:GetItemName(p[1])) end
    if d.c.h then tinsert(parts, d.c.h .. " " .. NR:T("honor")) end
    if d.c.p then tinsert(parts, d.c.p .. " " .. NR:T("arena")) end
  end
  return concat(parts, " + ")
end

-- NPC własnej frakcji: najpierw w strefie gracza, potem strefami.
local function npcRows(out, e, list, icon, color)
  local rows, mine = {}, side()
  for _, id in ipairs(list) do
    local n = T.N[id]
    if not (n.f and mine and n.f ~= mine) then
      local s = spotOf(n)
      local zone = NR:GetZoneName(s.a)
      local text = NR:Plain(n.n) .. " - " .. zone
      if s.x then text = text .. format(" (%.1f, %.1f)", s.x, s.y) end
      if n.w then text = text .. " [" .. NR:T("event_only", n.w) .. "]" end
      tinsert(rows, { kind = "npc", text = text, icon = icon, color = color, key = zone .. "\001" .. n.n,
        near = s.a == NR.playerAreaID, npc = s.x and id or nil, at = s, e = e })
    end
  end
  sort(rows, function(a, b)
    if a.near ~= b.near then return a.near end
    return a.key < b.key
  end)
  for _, r in ipairs(rows) do tinsert(out, r) end
  return #rows
end

local function countNPC(list)
  local n, mine = 0, side()
  for _, id in ipairs(list) do
    if not (T.N[id].f and mine and T.N[id].f ~= mine) then n = n + 1 end
  end
  return n
end

local function stepRow(e, selected)
  local d = e.d
  local parts = { NR:T("level_fmt", max(1, d.l)) }
  if d.q > 0 then tinsert(parts, NR:T("tr_at_skill", d.q)) end
  tinsert(parts, NR:FormatMoney(d.m))
  local name = e.cold and Train:Name(e) or Train:RankName(e.r) .. (e.cat == "ride" and "" or " " .. e.from .. " -> " .. e.to)
  local state = Train:State(e)
  return { kind = "step", go = not selected and e or nil, icon = Train:Icon(e), color = COLORS[state],
    text = (selected and "> " or "") .. name .. ": " .. concat(parts, ", ") }
end

local HINTS = {
  PALADIN = { [1] = "tr_hint_paladin" }, WARLOCK = { [1] = "tr_hint_warlock" }, DRUID = { [3] = "tr_hint_druid" },
}

-- Wszystko, czego potrzebuje prawy panel okna.
function Train:Details(e)
  local out, d = {}, e.d
  local state, why = self:State(e)
  local res = { name = self:Name(e), icon = self:Icon(e), color = COLORS[state], sources = out, item = e.item,
    sub = NR:T("tr_state" .. state), info1 = "", info2 = "", info3 = "" }
  if #why > 0 then res.sub = NR:T("tr_missing", concat(why, ", ")) end

  if e.v then
    res.info1 = NR:T("tr_from_level", max(1, d.l)) .. ", Riding " .. d.q
    res.info2 = NR:T("tr_price", price(d))
    if d.g then
      res.info3 = NR:T(d.e and "tr_rep_other" or "tr_rep", NR:FactionName(d.g), NR:StandingName(d.g, d.h))
    end
    header(out, "tr_h_vendors", countNPC(d.v))
    npcRows(out, e, d.v, ICONS .. "INV_Misc_Coin_01", { 1, 0.85, 0.3 })
    return res
  end

  res.info1 = NR:T("tr_from_level", max(1, d.l)) .. (d.q > 0 and ", " .. NR:T("tr_at_skill", d.q) or "")
  res.info2 = NR:T("tr_price", NR:FormatMoney(d.m)) .. " " .. NR:T("tr_base")
  if e.cat == "ride" then
    res.info3 = e.cold and NR:T("tr_cold") or NR:T(e.r < 3 and "tr_ground" or "tr_fly", RIDE_STEP[e.r])
  else
    res.info3 = NR:T("tr_gives", e.from, e.to)
  end

  header(out, "tr_h_steps", self:CatName(e.cat))
  for _, x in ipairs(self:Entries()) do
    if x.cat == e.cat then tinsert(out, stepRow(x, x == e)) end
  end
  if e.cat == "ride" then
    local hint = HINTS[class()] and HINTS[class()][e.r]
    if hint then info(out, NR:T(hint), GOLD) end
    if e.cold then
      info(out, NR:T("tr_hint_tome1"), DIM)
      info(out, NR:T("tr_hint_tome2"), DIM)
    elseif e.r == 1 and class() ~= "DEATHKNIGHT" then
      info(out, NR:T("tr_hint_mail"), DIM)
    end
  end
  header(out, "tr_h_trainers", countNPC(d.t))
  npcRows(out, e, d.t, self:Icon(e), { 0.5, 0.8, 1 })
  return res
end

-- ---------------------------------------------------------------------------
-- wskazanie NPC na mapie
-- ---------------------------------------------------------------------------

function Train:ShowNPC(src)
  if not (src.npc and NR.Map) then return end
  if NR.GUI then NR.GUI:Hide() end
  NR.layer = nil   -- piny zbierania zasłaniałyby wskazanego NPC
  NR.focus = { npcID = src.npc, spot = src.at, e = src.e }
  NR.Map:ShowArea(src.at.a, src.at.v or 0)
end

function Train:ClearFocus()
  NR.focus = nil
  if NR.Map then NR.Map:Update() end
end

function Train:FocusTip(tip, focus)
  local n = T.N[focus.npcID]
  tip:AddLine(NR:Plain(n.n), 1, 0.82, 0)
  tip:AddLine(self:Name(focus.e), 1, 1, 1)
  local state, why = self:State(focus.e)
  local c = COLORS[state]
  tip:AddLine(#why > 0 and NR:T("tr_missing", concat(why, ", ")) or NR:T("tr_state" .. state), c[1], c[2], c[3])
  tip:AddLine(NR:T("tr_price", price(focus.e.d)), 0.9, 0.9, 0.9)
end

-- ---------------------------------------------------------------------------
-- start i polecenia
-- ---------------------------------------------------------------------------

-- Nagłówek nad listą i podpowiedź najbliższego kroku w stopce.
function Train:Summary(cat)
  local lvl = NR:T("tr_level", level())
  if cat == "mount" then return self:CatName(cat) .. ". " .. lvl, nil end
  if cat == "mine" or cat == "all" then
    local n = #self:List(cat, "now", "", false)
    return lvl .. ". " .. NR:T("tr_now_count", n), nil
  end
  local rank, cap = self:Skill(cat)
  local text = self:CatName(cat) .. ": "
  if not rank then return text .. "?", NR:T("tr_unknown") end
  text = text .. (cap == 0 and NR:T("tr_none") or cat == "ride" and tostring(cap) or rank .. "/" .. cap) .. ". " .. lvl
  for _, e in ipairs(self:Entries()) do
    if e.cat == cat then
      local state, why = self:State(e)
      if state == 2 then return text, NR:T("tr_next_now", self:Name(e)) end
      if state ~= 1 then return text, NR:T("tr_next", self:Name(e), concat(why, ", ")) end
    end
  end
  return text, NR:T("tr_all_done")
end

local ALIASES = {
  mine = "mine", moje = "mine", all = "all", wszystkie = "all",
  riding = "ride", ride = "ride", jazda = "ride", mount = "mount", mounts = "mount", wierzchowce = "mount",
  herbalism = "herb", ziola = "herb", skinning = "skin", skorowanie = "skin", fishing = "fish", lowienie = "fish",
  mining = "mine2", gornictwo = "mine2",
}

-- /nr train [riding|mounts|profesja]
function Train:Command(rest)
  local text = NR:Normalize(rest or "")
  local cat = ALIASES[text]
  if not cat and text ~= "" then
    local pi = NR:FindProfession(rest)
    for _, c in ipairs(self.cats) do
      if pi and c.prof == pi then cat = c.key end
    end
    if not cat then
      NR:Printf(NR:T("msg_prof_not_found"), tostring(rest))
      return
    end
  end
  if NR.GUI then NR.GUI:ShowPanel("train", cat) end
end

function Train:Init()
  if self.inited or not T then return end
  self.inited = true
  for id, it in pairs(T.I) do
    if not D.I[id] then D.I[id] = it end
  end
  for id, name in pairs(T.F) do
    if not D.F[id] then D.F[id] = name end
  end
end
