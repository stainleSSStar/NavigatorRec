-- NavigatorRec — rdzeń: dostęp do bazy, indeksy, narzędzia pomocnicze.
-- Wszystkie pliki addona współdzielą tabelę `ns` (drugi argument vararg).
local addonName, ns = ...

local NR = ns
NR.name = addonName
NR.version = "1.4.0"

local D = NavigatorRec_Data
NR.Data = D

local tinsert, tremove, sort = table.insert, table.remove, table.sort
local format, lower, gsub, sub, byte = string.format, string.lower, string.gsub, string.sub, string.byte
local match, concat = string.match, table.concat
local sqrt, floor = math.sqrt, math.floor

local DEFAULT_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"
NR.DEFAULT_ICON = DEFAULT_ICON

-- ---------------------------------------------------------------------------
-- teksty i komunikaty
-- ---------------------------------------------------------------------------

-- Każdy tekst z lokalizacji przechodzi przez NR:Plain(), więc w interfejsie
-- nigdy nie zostaje znak spoza zestawu fontu 3.3.5a (polskie znaki diakrytyczne
-- w domyślnym foncie klienta nie mają glifów i wyświetlają się jako puste pola).
function NR:T(key, ...)
  local L = self.L or (self.Locales and self.Locales.pl)
  local s = L and L[key]
  if s == nil and self.Locales and self.Locales.en then
    s = self.Locales.en[key]
  end
  if s == nil then return key end
  local out = s
  if select("#", ...) > 0 then
    local ok, res = pcall(format, s, ...)
    if ok then out = res end
  end
  return self:Plain(out)
end

function NR:SetLanguage(lang)
  if lang ~= "en" then lang = "pl" end
  self.lang = lang
  self.L = self.Locales[lang]
  if self.db then self.db.lang = lang end
  if self.inited then
    if self.GUI then self.GUI:UpdateLabels() end
    if self.Map then self.Map:UpdateLocale() end
  end
end

function NR:Print(msg)
  local text = "|cff33ff99NavigatorRec|r " .. tostring(msg)
  local f = DEFAULT_CHAT_FRAME
  if f and f.AddMessage then
    f:AddMessage(text)
  elseif print then
    print(text)
  end
end

function NR:Printf(fmt, ...)
  local ok, res = pcall(format, fmt, ...)
  self:Print(ok and res or fmt)
end

-- ---------------------------------------------------------------------------
-- tekst: normalizacja (wyszukiwanie bez polskich znaków) i ucinanie
-- ---------------------------------------------------------------------------

local DIACRITICS = {
  ["ą"] = "a", ["ć"] = "c", ["ę"] = "e", ["ł"] = "l", ["ń"] = "n",
  ["ó"] = "o", ["ś"] = "s", ["ź"] = "z", ["ż"] = "z",
  ["Ą"] = "a", ["Ć"] = "c", ["Ę"] = "e", ["Ł"] = "l", ["Ń"] = "n",
  ["Ó"] = "o", ["Ś"] = "s", ["Ź"] = "z", ["Ż"] = "z",
  ["ä"] = "a", ["ö"] = "o", ["ü"] = "u", ["é"] = "e", ["è"] = "e",
  ["ê"] = "e", ["á"] = "a", ["à"] = "a", ["â"] = "a", ["í"] = "i",
  ["ú"] = "u", ["ñ"] = "n", ["ø"] = "o", ["å"] = "a",
  ["Ä"] = "a", ["Ö"] = "o", ["Ü"] = "u", ["É"] = "e", ["È"] = "e",
  ["Ê"] = "e", ["Á"] = "a", ["À"] = "a", ["Â"] = "a", ["Í"] = "i",
  ["Ú"] = "u", ["Ñ"] = "n", ["Ø"] = "o", ["Å"] = "a",
}

-- Ta sama mapa do WYŚWIETLANIA: zachowuje wielkość liter (Ż -> Z, ł -> l),
-- bo w wyszukiwaniu i tak wszystko sprowadzamy do małych liter.
local PLAIN = {
  ["ą"] = "a", ["ć"] = "c", ["ę"] = "e", ["ł"] = "l", ["ń"] = "n",
  ["ó"] = "o", ["ś"] = "s", ["ź"] = "z", ["ż"] = "z",
  ["Ą"] = "A", ["Ć"] = "C", ["Ę"] = "E", ["Ł"] = "L", ["Ń"] = "N",
  ["Ó"] = "O", ["Ś"] = "S", ["Ź"] = "Z", ["Ż"] = "Z",
  ["ä"] = "a", ["ö"] = "o", ["ü"] = "u", ["é"] = "e", ["è"] = "e",
  ["ê"] = "e", ["á"] = "a", ["à"] = "a", ["â"] = "a", ["í"] = "i",
  ["ú"] = "u", ["ñ"] = "n", ["ø"] = "o", ["å"] = "a",
  ["Ä"] = "A", ["Ö"] = "O", ["Ü"] = "U", ["É"] = "E", ["È"] = "E",
  ["Ê"] = "E", ["Á"] = "A", ["À"] = "A", ["Â"] = "A", ["Í"] = "I",
  ["Ú"] = "U", ["Ñ"] = "N", ["Ø"] = "O", ["Å"] = "A",
}

-- Pojedynczy przebieg gsub po wielobajtowych sekwencjach UTF-8 (Lua 5.1 nie
-- zna alternatywy w wzorcach, więc mapujemy całe sekwencje przez funkcję).
local function stripDiacritics(text, map)
  if type(text) ~= "string" then return text end
  return (gsub(text, "[\194-\244][\128-\191]+", function(ch)
    return map[ch] or ch
  end))
end

-- Tekst do wyświetlenia: bez znaków diakrytycznych, z zachowaniem wielkości.
-- Używane dla wszystkiego, co trafia na ekran (lokalizacja, nazwy z klienta,
-- nazwy z bazy), bo domyślny font 3.3.5a nie ma glifów dla polskich znaków.
function NR:Plain(text)
  if text == nil then return "" end
  return stripDiacritics(tostring(text), PLAIN)
end

function NR:Normalize(text)
  if not text then return "" end
  return lower(stripDiacritics(text, DIACRITICS))
end

-- Ucina tekst bez rozcinania znaku UTF-8 w połowie.
function NR:Truncate(text, maxLen)
  if not text then return "" end
  if #text <= maxLen then return text end
  local cut = maxLen
  while cut > 1 do
    local b = byte(text, cut)
    if b < 128 or b >= 192 then break end
    cut = cut - 1
  end
  if cut <= 1 then return "..." end
  local b = byte(text, cut)
  if b < 128 then
    return sub(text, 1, cut) .. "..."
  end
  return sub(text, 1, cut - 1) .. "..."
end

-- Dopasowuje tekst do pola o zadanej szerokości (w pikselach), skracając go z "...".
-- Gdy klient nie potrafi zmierzyć tekstu, zostaje limit znaków (maxLen).
function NR:FitText(fs, text, maxWidth, maxLen)
  if not fs then return end
  text = tostring(text or "")
  if maxLen and #text > maxLen then text = self:Truncate(text, maxLen) end
  fs:SetText(text)
  if not maxWidth or not fs.GetStringWidth then return end
  if (fs:GetStringWidth() or 0) <= maxWidth then return end
  local lo, hi = 1, #text
  local best = self:Truncate(text, 1)
  while lo <= hi do
    local mid = floor((lo + hi) / 2)
    local cand = self:Truncate(text, mid)
    fs:SetText(cand)
    if (fs:GetStringWidth() or 0) <= maxWidth then
      best = cand
      lo = mid + 1
    else
      hi = mid - 1
    end
  end
  fs:SetText(best)
end

-- ---------------------------------------------------------------------------
-- wygląd ramek (SetBackdrop z zamiennikiem dla klientów bez tła)
-- ---------------------------------------------------------------------------

local BACKDROP = {
  bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
  edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
  tile = true, tileSize = 16, edgeSize = 16,
  insets = { left = 5, right = 5, top = 5, bottom = 5 },
}

function NR:StylePanel(frame, alpha, borderColor)
  if not frame then return false end
  local bc = borderColor or { 0.35, 0.35, 0.42 }
  local a = alpha or 0.94
  if frame.SetBackdrop then
    local ok = pcall(frame.SetBackdrop, frame, BACKDROP)
    if ok then
      if frame.SetBackdropColor then
        pcall(frame.SetBackdropColor, frame, 0.05, 0.05, 0.07, a)
      end
      if frame.SetBackdropBorderColor then
        pcall(frame.SetBackdropBorderColor, frame, bc[1], bc[2], bc[3], 1)
      end
      return true
    end
  end
  -- zamiennik: jednolite tło + cztery cienkie linie
  local bg = frame:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  bg:SetTexture(0.05, 0.05, 0.07, a)
  local function line(p1, p2, horizontal)
    local t = frame:CreateTexture(nil, "BORDER")
    t:SetTexture(bc[1], bc[2], bc[3], 1)
    t:SetPoint(p1, 0, 0)
    t:SetPoint(p2, 0, 0)
    if horizontal then t:SetHeight(1) else t:SetWidth(1) end
    return t
  end
  line("TOPLEFT", "TOPRIGHT", true)
  line("BOTTOMLEFT", "BOTTOMRIGHT", true)
  line("TOPLEFT", "BOTTOMLEFT", false)
  line("TOPRIGHT", "BOTTOMRIGHT", false)
  return false
end

-- ---------------------------------------------------------------------------
-- hooki i timery
-- ---------------------------------------------------------------------------

function NR:HookGlobal(name, fn)
  local orig = _G[name]
  if type(orig) ~= "function" then return false end
  self.hooks = self.hooks or {}
  if self.hooks[name] then return false end
  self.hooks[name] = true
  if hooksecurefunc then
    local ok = pcall(hooksecurefunc, name, fn)
    if ok then return true end
  end
  _G[name] = function(...)
    local r1, r2, r3, r4, r5, r6, r7, r8 = orig(...)
    fn(...)
    return r1, r2, r3, r4, r5, r6, r7, r8
  end
  return true
end

function NR:HookMethod(obj, name, fn)
  if type(obj) ~= "table" then return false end
  local orig = obj[name]
  if type(orig) ~= "function" then return false end
  local key = "nrHooked_" .. name
  if obj[key] then return false end
  obj[key] = true
  if hooksecurefunc then
    local ok = pcall(hooksecurefunc, obj, name, fn)
    if ok then return true end
  end
  obj[name] = function(self, ...)
    local r1, r2, r3, r4, r5, r6, r7, r8 = orig(self, ...)
    fn(self, ...)
    return r1, r2, r3, r4, r5, r6, r7, r8
  end
  return true
end

local timers = {}
local timerFrame

function NR:After(delay, func)
  if type(func) ~= "function" then return end
  if not timerFrame then
    timerFrame = CreateFrame("Frame")
    timerFrame:Hide()
    timerFrame:SetScript("OnUpdate", function(self)
      local now = GetTime()
      for i = #timers, 1, -1 do
        local t = timers[i]
        if now >= t.at then
          tremove(timers, i)
          local ok, err = pcall(t.func)
          if not ok then NR:Printf(NR:T("msg_error"), tostring(err)) end
        end
      end
      if #timers == 0 then self:Hide() end
    end)
  end
  tinsert(timers, { at = GetTime() + (delay or 0), func = func })
  timerFrame:Show()
end

-- ---------------------------------------------------------------------------
-- indeksy bazy (budowane raz przy starcie)
-- ---------------------------------------------------------------------------

function NR:BuildIndexes()
  local idx = {}
  self.idx = idx
  idx.itemRecipes = {}     -- [itemID] = {sid,...}   przedmioty uczące
  idx.craftRecipes = {}    -- [itemID] = {sid,...}   wytwarzane przedmioty
  idx.enchantRecipes = {}  -- [enchantID] = {sid,...}
  idx.npcRecipes = {}      -- [npcID] = {sid,...}
  idx.recipeNPCs = {}      -- [sid] = { [npcID] = true }
  idx.npcVendor = {}
  idx.npcTrainer = {}
  idx.npcQuest = {}
  idx.npcProf = {}         -- [npcID] = główna profesja
  idx.profRecipes = {}     -- [profIdx] = {sid,...}
  idx.areaNPCs = {}        -- [wmaID] = { [wariant] = {npcID,...} }
  idx.npcSpots = {}        -- [npcID] = { [wmaID] = { [wariant] = spot } }
  idx.areaByFile = {}      -- nazwa pliku mapy -> wmaID (kontynenty)
  idx.areaByFileAny = {}   -- nazwa pliku mapy -> wmaID (dowolny obszar)
  idx.areaNames = {}       -- AreaID -> nazwa strefy

  for pi in pairs(D.P) do idx.profRecipes[pi] = {} end

  local npcSets = {}
  local function addNPC(nid, sid, kind)
    if not nid or nid == 0 then return end
    local set = npcSets[nid]
    if not set then set = {}; npcSets[nid] = set end
    if not set[sid] then
      set[sid] = true
      local l = idx.npcRecipes[nid]
      if not l then l = {}; idx.npcRecipes[nid] = l end
      tinsert(l, sid)
    end
    local rs = idx.recipeNPCs[sid]
    if not rs then rs = {}; idx.recipeNPCs[sid] = rs end
    rs[nid] = true
    if kind == "vendor" then
      idx.npcVendor[nid] = true
    elseif kind == "trainer" then
      idx.npcTrainer[nid] = true
    else
      idx.npcQuest[nid] = true
    end
  end

  for sid, r in pairs(D.R) do
    local pl = idx.profRecipes[r.p]
    if pl then tinsert(pl, sid) end
    if r.i then
      for _, item in ipairs(r.i) do
        local l = idx.itemRecipes[item]
        if not l then l = {}; idx.itemRecipes[item] = l end
        tinsert(l, sid)
      end
    end
    if r.c then
      local l = idx.craftRecipes[r.c]
      if not l then l = {}; idx.craftRecipes[r.c] = l end
      tinsert(l, sid)
    end
    if r.e then
      local l = idx.enchantRecipes[r.e]
      if not l then l = {}; idx.enchantRecipes[r.e] = l end
      tinsert(l, sid)
    end
    if r.v then
      for _, nid in ipairs(r.v) do addNPC(nid, sid, "vendor") end
    end
    if r.t then
      for _, nid in ipairs(r.t) do addNPC(nid, sid, "trainer") end
    end
    if r.q then
      for _, qid in ipairs(r.q) do
        local q = D.Q[qid]
        if q and q.g and q.g ~= 0 then addNPC(q.g, sid, "quest") end
      end
    end
  end

  for nid, n in pairs(D.N) do
    if n.sp then
      local t = {}
      local seen = {}
      for _, s in ipairs(n.sp) do
        local key = s.a .. ":" .. s.v
        if not seen[key] then
          seen[key] = true
          local byVar = t[s.a]
          if not byVar then byVar = {}; t[s.a] = byVar end
          byVar[s.v] = s
          local av = idx.areaNPCs[s.a]
          if not av then av = {}; idx.areaNPCs[s.a] = av end
          local l = av[s.v]
          if not l then l = {}; av[s.v] = l end
          tinsert(l, nid)
        end
      end
      idx.npcSpots[nid] = t
    end
  end

  local wids = {}
  for wid in pairs(D.A) do tinsert(wids, wid) end
  sort(wids)
  for _, wid in ipairs(wids) do
    local a = D.A[wid]
    if a.k then
      local key = lower(a.k)
      if a.a == 0 then idx.areaByFile[key] = wid end
      if (a.r or a.f) and not idx.areaByFileAny[key] then idx.areaByFileAny[key] = wid end
    end
    if a.a and a.a ~= 0 and a.n and not idx.areaNames[a.a] then
      idx.areaNames[a.a] = a.n
    end
  end

  for nid, list in pairs(idx.npcRecipes) do
    local counts = {}
    for _, sid in ipairs(list) do
      local r = D.R[sid]
      if r then counts[r.p] = (counts[r.p] or 0) + 1 end
    end
    local best, bestN = nil, 0
    for pi, n in pairs(counts) do
      if n > bestN or (n == bestN and best and pi < best) then
        best, bestN = pi, n
      end
    end
    idx.npcProf[nid] = best
  end
end

-- ---------------------------------------------------------------------------
-- obszary i współrzędne
-- ---------------------------------------------------------------------------

-- GetCurrentMapAreaID() zwraca ID z WorldMapArea powiększone o 1.
function NR:ResolveArea(id)
  if not id then return nil end
  local A = self.Data.A
  local a = A[id]
  if a then return id, a end
  if id % 10 == 0 then
    local id2 = id / 10
    a = A[id2]
    if a then return id2, a end
  end
  return nil
end

function NR:ActiveVariant(area)
  if area and area.f then
    local maxFloor = 0
    for k in pairs(area.f) do
      if k > maxFloor then maxFloor = k end
    end
    local lvl = GetCurrentMapDungeonLevel and GetCurrentMapDungeonLevel() or 0
    -- WorldMapFrame.lua: z mapą terenu poziom 1 to teren, a piętra są o 1 dalej
    if lvl and lvl >= 1 and DungeonUsesTerrainMap and DungeonUsesTerrainMap() then
      lvl = lvl - 1
      if lvl == 0 then return 0 end
    end
    if lvl and lvl >= 1 and lvl <= maxFloor and area.f[lvl] then return lvl end
    if area.d and area.d > 0 and area.f[area.d] then return area.d end
  end
  return 0
end

function NR:GetRect(wid, variant)
  local a = self.Data.A[wid]
  if not a then return nil end
  if variant and variant > 0 and a.f and a.f[variant] then return a.f[variant] end
  return a.r
end

function NR:GetSpot(nid, wid, variant)
  local t = self.idx.npcSpots[nid]
  if not t then return nil end
  local byVar = t[wid]
  if not byVar then return nil end
  return byVar[variant or 0]
end

-- Główny punkt NPC. Gdy gracz stoi w jednej ze stref, w których jest NPC (albo
-- ogląda jej mapę), preferujemy tę strefę — inaczej wiersz źródła pokazywałby
-- współrzędne z innego kontynentu.
function NR:GetBestSpot(nid)
  local n = self.Data.N[nid]
  if not n or not n.sp then return nil end
  -- Gdy mapa jest otwarta, GetCurrentMapAreaID() zwraca oglądaną mapę, a nie
  -- strefę gracza (dlatego TrackZone aktualizuje playerAreaID tylko przy
  -- zamkniętej mapie). Preferujemy to, na co użytkownik patrzy.
  local here
  if WorldMapFrame and WorldMapFrame.IsShown and WorldMapFrame:IsShown() then
    here = self.currentAreaID
  else
    here = self.playerAreaID or self.currentAreaID
  end
  local best
  for _, s in ipairs(n.sp) do
    if s.p then
      if not here or s.a == here then return s end
      if not best then best = s end
    end
  end
  if best then return best end
  -- brak punktu głównego: najpierw strefa gracza, potem pierwszy z listy
  for _, s in ipairs(n.sp) do
    if here and s.a == here then return s end
  end
  return n.sp[1]
end

function NR:GetZoneName(wid)
  local a = self.Data.A[wid]
  if not a then return self:T("zone_unknown") end
  local cn = self.clientZoneNames and self.clientZoneNames[wid]
  if cn then return self:Plain(cn) end
  if a.n then return self:Plain(a.n) end
  return self:T("zone_unknown")
end

local function DirectionName(dE, dN)
  local a, b = math.abs(dE), math.abs(dN)
  if a < 1e-6 and b < 1e-6 then return nil end
  local ratio = (b > 0) and (a / b) or 1e9
  if ratio < 0.4142 then return NR:T(dN > 0 and "dir_N" or "dir_S") end
  if ratio > 2.4142 then return NR:T(dE > 0 and "dir_E" or "dir_W") end
  if dN > 0 then return NR:T(dE > 0 and "dir_NE" or "dir_NW") end
  return NR:T(dE > 0 and "dir_SE" or "dir_SW")
end

-- Odległość i kierunek od gracza do punktu (tylko w tej samej strefie).
-- Prostokąt mapy jest w jednostkach świata (jardach), więc różnice
-- przeliczamy z powrotem na jardy.
function NR:DistanceTo(wid, variant, x, y)
  if not GetPlayerMapPosition then return nil end
  local px, py = GetPlayerMapPosition("player")
  if not px or not py or (px == 0 and py == 0) then return nil end
  -- GetPlayerMapPosition liczy względem OGLĄDANEJ mapy, więc tylko dla niej
  -- odległość ma sens
  if wid ~= self.currentAreaID then return nil end
  local rect = self:GetRect(wid, variant)
  if not rect then return nil end
  local l, r, t, b = rect[1], rect[2], rect[3], rect[4]
  local dE = (x - px * 100) / 100 * (l - r)
  local dN = (py * 100 - y) / 100 * (t - b)
  local dist = sqrt(dE * dE + dN * dN)
  if dist < 0.5 then return 0, nil end
  return floor(dist + 0.5), DirectionName(dE, dN)
end

function NR:TrackZone()
  if WorldMapFrame and WorldMapFrame.IsShown and WorldMapFrame:IsShown() then return end
  -- Po przejściu do innej strefy klient trzyma poprzednią mapę, dopóki ktoś nie
  -- poprosi o bieżącą. Bez tego stara strefa dostawała nazwę nowej.
  if SetMapToCurrentZone then SetMapToCurrentZone() end
  self.playerAreaID = nil
  local id = GetCurrentMapAreaID and GetCurrentMapAreaID()
  if not id or id <= 0 then return end
  local wid, area = self:ResolveArea(id - 1)
  if not area then return end
  self.playerAreaID = wid
  local zt = GetZoneText and GetZoneText()
  if zt and zt ~= "" then
    self.clientZoneNames = self.clientZoneNames or {}
    self.clientZoneNames[wid] = zt
  end
end

-- ---------------------------------------------------------------------------
-- nazwy, ikony, jakość
-- ---------------------------------------------------------------------------

local nameCache, normCache = {}, {}

function NR:GetRecipeName(sid)
  local n = nameCache[sid]
  if n then return n end
  n = nil
  if GetSpellInfo then
    local nm = GetSpellInfo(sid)
    if nm and nm ~= "" then n = nm end
  end
  if not n then
    local r = self.Data.R[sid]
    if r and r.i and r.i[1] then n = self:GetItemName(r.i[1]) end
  end
  if not n then n = "#" .. tostring(sid) end
  n = self:Plain(n)
  nameCache[sid] = n
  return n
end

function NR:GetNormalizedRecipeName(sid)
  local n = normCache[sid]
  if n then return n end
  n = self:Normalize(self:GetRecipeName(sid))
  normCache[sid] = n
  return n
end

function NR:GetItemName(itemID)
  local it = self.Data.I[itemID]
  if GetItemInfo then
    local nm = GetItemInfo(itemID)
    if nm and nm ~= "" then return self:Plain(nm) end
  end
  if it and it.n then return self:Plain(it.n) end
  return "#" .. tostring(itemID)
end

function NR:GetItemQuality(itemID)
  if GetItemInfo then
    local _, _, q = GetItemInfo(itemID)
    if q then return q end
  end
  local it = self.Data.I[itemID]
  return (it and it.q) or 1
end

function NR:GetItemIcon(itemID)
  if GetItemIcon then
    local t = GetItemIcon(itemID)
    if t then return t end
  end
  return nil
end

function NR:GetRecipeQuality(sid)
  local r = self.Data.R[sid]
  if not r then return 1 end
  if r.c then return self:GetItemQuality(r.c) end
  if r.i and r.i[1] then return self:GetItemQuality(r.i[1]) end
  return 1
end

function NR:QualityColor(q)
  local c = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
  if c then return c.r, c.g, c.b end
  return 1, 1, 1
end

-- Ikona zaklęcia po ID. W 3.3.5a GetSpellTexture przyjmuje INDEKS w książce
-- zaklęć i typ książki (SpellBookFrame.lua: GetSpellTexture(id, bookType)),
-- więc wołanie go z ID zaklęcia zwraca nil. Dla ID bierzemy ikonę z GetSpellInfo
-- (trzecia wartość) — tak robi sam klient (MultiCastActionBarFrame.lua).
function NR:GetSpellIcon(sid)
  if not sid or not GetSpellInfo then return nil end
  local _, _, icon = GetSpellInfo(sid)
  if icon and icon ~= "" then return icon end
  return nil
end

function NR:GetRecipeIcon(sid)
  local r = self.Data.R[sid]
  local tex = self:GetSpellIcon(sid)
  if not tex and r then
    if r.c then tex = self:GetItemIcon(r.c) end
    if not tex and r.i and r.i[1] then tex = self:GetItemIcon(r.i[1]) end
  end
  return tex or DEFAULT_ICON
end

function NR:GetProfessionName(pi)
  local p = self.Data.P[pi]
  if not p then return "?" end
  if GetSpellInfo then
    local nm = GetSpellInfo(p.s)
    if nm and nm ~= "" then return self:Plain(nm) end
  end
  return self:Plain(p.n)
end

function NR:GetProfessionIcon(pi)
  local p = self.Data.P[pi]
  if not p then return DEFAULT_ICON end
  return self:GetSpellIcon(p.s) or DEFAULT_ICON
end

function NR:ItemCached(itemID)
  if not GetItemInfo then return true end
  return GetItemInfo(itemID) ~= nil
end

-- ---------------------------------------------------------------------------
-- tooltipy addona
-- ---------------------------------------------------------------------------
-- Tooltipy pokazywane przez addon (pin na mapie, przycisk przedmiotu, przycisk
-- minimapy, przycisk trybu pinów) NIE korzystają z GameTooltip klienta. Na części
-- klientów 3.3.5a GameTooltip jest przezroczysty albo pokazuje pustą ramkę,
-- a my nie mamy wpływu na jego szablon. Budujemy więc własną ramkę:
--   * tło to jednolity kolor (tekstura bez pliku) — nie zależy od żadnego MPQ,
--   * obramowanie to cztery cienkie paski,
--   * napisy to własne FontStringi z fontem z szablonu FrameXML, a gdyby
--     szablon nie istniał — z fontem ustawionym wprost.
-- Dzięki temu i tekst, i tło są zawsze czytelne.

local TIP_PAD_X, TIP_PAD_Y = 12, 9
local TIP_LINE_H = 14
local TIP_MIN_W = 80
local TIP_MAX_LINES = 60
local TIP_BG = { 0.05, 0.05, 0.09, 0.95 }
local TIP_BORDER = { 0.45, 0.45, 0.58, 1 }
local TIP_FONT = "Fonts\\FRIZQT__.TTF"
local TIP_FONT_SIZE = 11

local TIP_ANCHORS = {
  ANCHOR_RIGHT = { "LEFT", "RIGHT", 10, 0 },
  ANCHOR_LEFT = { "RIGHT", "LEFT", -10, 0 },
  ANCHOR_TOP = { "BOTTOM", "TOP", 0, 10 },
  ANCHOR_BOTTOM = { "TOP", "BOTTOM", 0, -10 },
  ANCHOR_NONE = { "CENTER", "CENTER", 0, 0 },
}

local Tip = {}
Tip.__index = Tip

local function newTipFrame(name)
  local f = CreateFrame("Frame", name, UIParent)
  f:SetFrameStrata("TOOLTIP")
  f:Hide()
  if f.SetClampedToScreen then pcall(f.SetClampedToScreen, f, true) end

  -- tło: jednolity kolor, bez żadnego pliku tekstury
  local bg = f:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  bg:SetTexture(TIP_BG[1], TIP_BG[2], TIP_BG[3], TIP_BG[4])
  f.nrBackground = bg

  local function edge(p1, p2, horizontal)
    local t = f:CreateTexture(nil, "BORDER")
    t:SetTexture(TIP_BORDER[1], TIP_BORDER[2], TIP_BORDER[3], TIP_BORDER[4])
    t:SetPoint(p1, 0, 0)
    t:SetPoint(p2, 0, 0)
    if horizontal then t:SetHeight(1) else t:SetWidth(1) end
    return t
  end
  f.nrBorders = {
    edge("TOPLEFT", "TOPRIGHT", true),
    edge("BOTTOMLEFT", "BOTTOMRIGHT", true),
    edge("TOPLEFT", "BOTTOMLEFT", false),
    edge("TOPRIGHT", "BOTTOMRIGHT", false),
  }
  return f
end

function Tip:Line(i)
  local fs = self.lines[i]
  if fs then return fs end
  local f = self.frame
  fs = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  fs:SetJustifyH("LEFT")
  fs:SetPoint("TOPLEFT", f, "TOPLEFT", TIP_PAD_X, -(TIP_PAD_Y + (i - 1) * TIP_LINE_H))
  -- szablon FontString z FrameXML; gdyby klient go nie miał, ustawiamy font wprost
  if fs.GetFont and fs.SetFont then
    local ok, font = pcall(fs.GetFont, fs)
    if ok and font == nil then pcall(fs.SetFont, fs, TIP_FONT, TIP_FONT_SIZE) end
  end
  self.lines[i] = fs
  return fs
end

function Tip:ClearLines()
  for i = 1, #self.lines do
    local fs = self.lines[i]
    if fs and fs.Hide then fs:Hide() end
  end
  self.count = 0
end

function Tip:AddOneLine(text, r, g, b)
  if self.count >= TIP_MAX_LINES then return end
  local i = self.count + 1
  local fs = self:Line(i)
  fs:SetText(text or "")
  if fs.SetTextColor then fs:SetTextColor(r or 1, g or 1, b or 1) end
  if fs.Show then fs:Show() end
  self.count = i
end

-- Tekst z "\n" (np. podpowiedź minimapy) rozkładamy na osobne wiersze: każda
-- linia tooltipa ma stałą wysokość, więc dwa wiersze w jednym napisie by się
-- nałożyły.
function Tip:AddLine(text, r, g, b)
  if type(text) ~= "string" or not string.find(text, "\n", 1, true) then
    return self:AddOneLine(text, r, g, b)
  end
  local pos = 1
  while pos <= #text do
    local s, e = string.find(text, "\n", pos, true)
    if not s then
      self:AddOneLine(string.sub(text, pos), r, g, b)
      break
    end
    self:AddOneLine(string.sub(text, pos, s - 1), r, g, b)
    pos = e + 1
  end
end

function Tip:NumLines() return self.count end

function Tip:SetOwner(owner, anchor)
  self.owner = owner
  self.anchor = anchor or "ANCHOR_RIGHT"
end

function Tip:Layout()
  local w = 0
  for i = 1, self.count do
    local fs = self.lines[i]
    if fs and fs.GetStringWidth then
      local ok, sw = pcall(fs.GetStringWidth, fs)
      if ok and type(sw) == "number" and sw > w then w = sw end
    end
  end
  local width = w + 2 * TIP_PAD_X
  if width < TIP_MIN_W then width = TIP_MIN_W end
  local n = self.count > 0 and self.count or 1
  self.frame:SetWidth(width)
  self.frame:SetHeight(n * TIP_LINE_H + 2 * TIP_PAD_Y)
end

function Tip:Show()
  self:Layout()
  local a = TIP_ANCHORS[self.anchor] or TIP_ANCHORS.ANCHOR_RIGHT
  local f = self.frame
  f:ClearAllPoints()
  if self.owner then
    f:SetPoint(a[1], self.owner, a[2], a[3], a[4])
  else
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
  end
  f:Show()
end

function Tip:Hide()
  if self.frame and self.frame.Hide then self.frame:Hide() end
end

function Tip:IsShown()
  if not (self.frame and self.frame.IsShown) then return false end
  return self.frame:IsShown() and true or false
end

function NR:CreateTooltip(name)
  if not (CreateFrame and UIParent) then return nil end
  local ok, f = pcall(newTipFrame, name)
  if not ok or not f then return nil end
  return setmetatable({
    frame = f, lines = {}, count = 0, owner = nil, anchor = "ANCHOR_RIGHT",
  }, Tip)
end

local sharedTip
function NR:GetTip()
  if not sharedTip then sharedTip = self:CreateTooltip("NavigatorRecTooltip") end
  return sharedTip
end

-- Ukryta ramka pomocnicza (GameTooltip z szablonem): dociąga dane przedmiotu
-- z serwera i dostarcza treść prawdziwego tooltipa przedmiotu, z której
-- korzysta własny tooltip addona.
local cacheTip
local CACHE_TIP_NAME = "NavigatorRecCacheTooltip"

function NR:GetCacheTip()
  if cacheTip then return cacheTip end
  if not (CreateFrame and UIParent) then return nil end
  local ok, tip = pcall(CreateFrame, "GameTooltip", CACHE_TIP_NAME, UIParent, "GameTooltipTemplate")
  if not ok or not tip then return nil end
  cacheTip = tip
  return tip
end

-- Ukrycie tooltipa w 3.3.5a zabiera mu właściciela i czyści linie, a tooltip bez
-- właściciela nie przyjmuje treści. Dlatego właściciela ustawiamy przed KAŻDYM
-- SetHyperlink, a linie czytamy, zanim ramka zostanie schowana.
local function loadCacheTip(tip, link)
  if tip.SetOwner then pcall(tip.SetOwner, tip, UIParent, "ANCHOR_NONE") end
  if tip.ClearLines then pcall(tip.ClearLines, tip) end
  return (pcall(tip.SetHyperlink, tip, link))
end

function NR:RequestItem(itemID)
  if not itemID or self:ItemCached(itemID) then return end
  local tip = self:GetCacheTip()
  if not tip or not tip.SetHyperlink then return end
  loadCacheTip(tip, "item:" .. itemID)
  -- SetHyperlink w 3.3.5a sam POKAZUJE tooltip (StaticPopup.xml, ItemRef.lua),
  -- a ten służy wyłącznie do dociągnięcia danych przedmiotu — chowamy go od razu,
  -- żeby na ekranie nie zostawała pusta ramka
  if tip.Hide then pcall(tip.Hide, tip) end
end

-- Czyta gotowe linie tooltipa przedmiotu z ukrytej ramki pomocniczej. Dzięki
-- temu własny tooltip addona pokazuje prawdziwą treść przedmiotu (nazwę, poziom,
-- statystyki), ale z gwarantowanym tłem i czytelnym tekstem.
local function readCacheTip(tip)
  local n = 0
  if tip.NumLines then
    local okN, v = pcall(tip.NumLines, tip)
    if okN and type(v) == "number" then n = v end
  end
  if n <= 0 then return nil end
  if not tip.GetName then return nil end
  local name = tip:GetName()
  if type(name) ~= "string" or name == "" then return nil end

  local out = {}
  for i = 1, n do
    local left = _G[name .. "TextLeft" .. i]
    local right = _G[name .. "TextRight" .. i]
    local lt = (left and left.GetText) and left:GetText() or nil
    local rt = (right and right.GetText) and right:GetText() or nil
    if type(lt) ~= "string" or lt == "" then lt = nil end
    if type(rt) ~= "string" or rt == "" then rt = nil end
    -- nieużyta prawa kolumna trzyma tekst z poprzedniego przedmiotu
    if rt and right.IsShown and not right:IsShown() then rt = nil end
    if lt or rt then
      local r, g, b = 1, 1, 1
      if left and left.GetTextColor then
        local okC, cr, cg, cb = pcall(left.GetTextColor, left)
        if okC and type(cr) == "number" and type(cg) == "number" and type(cb) == "number" then
          r, g, b = cr, cg, cb
        end
      end
      local text = lt or rt
      if lt and rt then text = lt .. "   " .. rt end
      tinsert(out, { text = text, r = r, g = g, b = b })
    end
  end
  if #out == 0 then return nil end
  return out
end

function NR:ReadItemLines(itemID, link)
  local tip = self:GetCacheTip()
  if not tip or not tip.SetHyperlink then return nil end
  -- przedmiot spoza pamięci klienta: SetHyperlink tylko prosi serwer o dane,
  -- a tooltip zawiera na razie samo "pobieranie informacji"
  local cached = self:ItemCached(itemID)
  local ok = loadCacheTip(tip, link or ("item:" .. itemID))
  local lines = (ok and cached) and readCacheTip(tip) or nil
  if tip.Hide then pcall(tip.Hide, tip) end
  return lines
end

local function qualityColor(q)
  local c = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
  if c and c.r then return c.r, c.g, c.b end
  return 1, 1, 1
end

-- Wypełnia własny tooltip danymi przedmiotu: prawdziwą treścią z klienta, a gdy
-- klient przedmiotu nie zna — nazwą z bazy i tym, co mamy.
function NR:FillItemTip(tip, itemID, link)
  if not tip or not itemID then return false end
  tip:ClearLines()

  local lines = self:ReadItemLines(itemID, link)
  if lines then
    for i = 1, #lines do
      tip:AddLine(lines[i].text, lines[i].r, lines[i].g, lines[i].b)
    end
    return true
  end

  local name, quality, itemLevel, minLevel
  if GetItemInfo then
    local ok, n, _, q, il, ml = pcall(GetItemInfo, itemID)
    if ok then name, quality, itemLevel, minLevel = n, q, il, ml end
  end
  name = name or self:GetItemName(itemID)
  local r, g, b = qualityColor(quality)
  tip:AddLine(name, r, g, b)
  if type(itemLevel) == "number" and itemLevel > 0 then
    tip:AddLine(self:T("tip_item_level", itemLevel), 1, 0.82, 0)
  end
  if type(minLevel) == "number" and minLevel > 0 then
    tip:AddLine(self:T("tip_req_level", minLevel), 1, 0.82, 0)
  end
  return false
end

-- Inicjalizacja modułu w pcall: błąd jednego modułu nie może wyłączyć
-- pozostałych (np. przycisku minimapy).
function NR:InitModule(mod, name)
  if type(mod) ~= "table" or type(mod.Init) ~= "function" then return false end
  local ok, err = pcall(mod.Init, mod)
  if not ok then
    self:Printf(self:T("msg_init_error"), tostring(name), tostring(err))
    return false
  end
  return true
end

-- ---------------------------------------------------------------------------
-- stan gracza: książka zaklęć, znane receptury, wykryte profesje
-- ---------------------------------------------------------------------------

-- Wyciąga numer z linku "|H<typ>:<id>" albo z gołego "<typ>:<id>".
local function linkNumber(link, kind)
  if type(link) ~= "string" then return nil end
  local id = match(link, "|H" .. kind .. ":(%d+)")
  if not id then
    local prefix = kind .. ":"
    if sub(link, 1, #prefix) == prefix then
      id = match(link, "^" .. kind .. ":(%d+)")
    end
  end
  return tonumber(id)
end

-- Usuwa recepturę ze znanych, także z zapisu postaci.
local function forgetRecipe(self, sid)
  if self.knownRecipes then self.knownRecipes[sid] = nil end
  local key = self:CharKey()
  local store = key and self.db and type(self.db.known) == "table" and self.db.known[key]
  if type(store) == "table" and type(store.r) == "table" then store.r[sid] = nil end
end

-- Link profesji: "trade:<zaklęcie>:<poziom>:<maks>:<GUID>:<bitmapa>". Bitmapa mówi
-- o każdej recepturze profesji, czy gracz ją zna: bit na wiersz z Links.lua, 6 bitów
-- na znak base64, od najmłodszego. Klient układa ją z zaklęć postaci, więc nie trzeba
-- otwierać okna rzemiosła. Podawać tylko WŁASNE linki gracza.
-- Zwraca numer profesji i opis odczytu albo nil, gdy to nie jest link profesji.
local BASE64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local linkOpeners
function NR:ReadTradeLink(link)
  local runs = NavigatorRec_Links
  if type(link) ~= "string" or not runs then return nil end
  local spell, rank, maxRank, bits = match(link, "trade:(%d+):(%d+):(%d+):%x+:([%w%+/]+)")
  if not spell then return nil end
  if not linkOpeners then
    -- ID w linku zależy od rangi profesji; wszystkie rangi są w jej wierszach
    linkOpeners = {}
    for pi, run in pairs(runs) do
      for _, id in ipairs(run) do
        if not D.R[id] then linkOpeners[id] = pi end
      end
    end
  end
  local pi = linkOpeners[tonumber(spell)]
  if not pi then return nil end
  local run = runs[pi]
  local res = { rank = tonumber(rank), maxRank = tonumber(maxRank),
    chars = #bits, want = math.ceil(#run / 6), known = 0 }
  -- inna długość = serwer albo klient ze zmienioną listą receptur: nie zgadujemy
  if res.chars ~= res.want then return pi, res end

  -- receptura bywa w kilku wierszach (osobne dla klas): wystarczy jeden ustawiony bit
  local has = {}
  for i, id in ipairs(run) do
    local c = floor((i - 1) / 6) + 1
    local v = string.find(BASE64, sub(bits, c, c), 1, true) - 1
    local sid = math.abs(id)
    if D.R[sid] and floor(v / 2 ^ ((i - 1) % 6)) % 2 == 1 and not has[sid] then
      has[sid] = true
      res.known = res.known + 1
    end
  end
  -- pusta bitmapa: zaklęcia postaci mogły się jeszcze nie wczytać
  if res.known == 0 then return pi, res end

  self.knownRecipes = self.knownRecipes or {}
  for sid in pairs(has) do self.knownRecipes[sid] = true end
  for _, id in ipairs(run) do
    if id > 0 and self.knownRecipes[id] and not has[id]
      and not (self.knownSpells and self.knownSpells[id]) then
      forgetRecipe(self, id)
    end
  end
  return pi, res
end

-- Skan książki zaklęć gracza.
--
-- 3.3.5a (SpellBookFrame.lua): GetNumSpellTabs() i GetSpellTabInfo(i) zwracają
-- nazwę zakładki, offset oraz liczbę zaklęć, a indeksy w zakładce to
-- offset+1 .. offset+numSpells — dokładnie tak liczy je SpellBook_GetSpellID.
-- ID zaklęcia czytamy z GetSpellLink(index, BOOKTYPE_SPELL), które zwraca dwa
-- linki; dla profesji drugi (tradeSkillLink) to link "trade:" z listą znanych
-- receptur (NR:ReadTradeLink) — główne źródło, niezależne od okna rzemiosła.
--
-- Nazw zaklęć z książki NIE porównujemy z nazwami receptur: w 3.3.5a książka
-- receptur nie zawiera, a zaklęcia o tej samej nazwie już tak (np. "Corruption"
-- czarnoksiężnika i kowalski topór), więc wychodziły z tego fałszywe trafienia.
--
-- Niezależnie od książki pytamy IsSpellKnown o każdą recepturę z bazy — raz,
-- podczas skanu. Dzięki temu filtrowanie listy (przy pełnej bazie to kilka
-- tysięcy pozycji na jedno odświeżenie) nie wykonuje zapytań do klienta.
-- Uwaga: w części klientów IsSpellKnown to ścisły obchód tablic książki
-- zaklęć i dla receptur zwraca false — dlatego źródeł jest kilka (książka,
-- okno rzemiosła w NR:ScanTradeSkill, komunikat o nauce, tooltip przedmiotu).
--
-- Potwierdzone receptury kasuje tylko link profesji, bo wymienia wszystkie znane.
-- Brak trafienia w innych źródłach nic nie znaczy: skan książki bywa pusty (zakładki gotowe dopiero po pierwszym
-- otwarciu), więc późniejszy pusty skan nie może cofnąć wcześniejszych trafień.
function NR:ScanSpellbook()
  local known, tabNames = {}, {}
  local info = { tabs = 0, scanned = 0, linked = 0, api = 0, book = 0 }
  local bookType = BOOKTYPE_SPELL or "spell"
  local seen, tradeLinks = {}, {}
  local recipes = self.knownRecipes or {}
  self.knownRecipes = recipes
  local bookSet = {}

  local function addKnown(id)
    if not id then return end
    known[id] = true
    if D.R[id] then
      recipes[id] = true
      bookSet[id] = true
    end
  end

  if IsSpellKnown then
    for sid in pairs(D.R) do
      local ok, k = pcall(IsSpellKnown, sid)
      if ok and k then
        known[sid] = true
        recipes[sid] = true
        info.api = info.api + 1
      end
    end
  end

  if not (GetNumSpellTabs and GetSpellTabInfo) then
    self.knownSpells = known
    self.spellTabNames = tabNames
    self.scanInfo = info
    return info
  end

  local okTabs, nTabs = pcall(GetNumSpellTabs)
  if not okTabs then nTabs = 0 end
  nTabs = tonumber(nTabs) or 0
  info.tabs = nTabs

  for t = 1, nTabs do
    local ok, tname, _, offset, numSpells, hOffset, hNum = pcall(GetSpellTabInfo, t)
    if ok then
      if tname and tname ~= "" then tabNames[self:Normalize(tname)] = true end
      offset, numSpells = tonumber(offset), tonumber(numSpells)
      hOffset, hNum = tonumber(hOffset), tonumber(hNum)
      local ranges = {}
      if offset and numSpells and numSpells > 0 then tinsert(ranges, { offset, numSpells }) end
      -- zakres "najwyższej rangi" (gdy CVar ShowAllSpellRanks jest wyłączony)
      if hOffset and hNum and hNum > 0 then tinsert(ranges, { hOffset, hNum }) end
      for _, rg in ipairs(ranges) do
        local first = rg[1] + 1
        local last = rg[1] + rg[2]
        if last - first > 2048 then last = first + 2048 end
        for i = first, last do
          if not seen[i] then
            seen[i] = true
            info.scanned = info.scanned + 1
            if GetSpellLink then
              local okL, l1, l2 = pcall(GetSpellLink, i, bookType)
              if okL then
                local s1, e1 = linkNumber(l1, "spell"), linkNumber(l1, "enchant")
                local s2, e2 = linkNumber(l2, "spell"), linkNumber(l2, "enchant")
                if s1 or e1 or s2 or e2 then info.linked = info.linked + 1 end
                addKnown(s1)
                addKnown(s2)
                addKnown(e1)
                addKnown(e2)
                for _, l in ipairs({ l1 or "", l2 or "" }) do
                  if type(l) == "string" and match(l, "trade:%d") then tinsert(tradeLinks, l) end
                end
              end
            end
          end
        end
      end
    end
  end

  for _ in pairs(bookSet) do info.book = info.book + 1 end

  self.knownSpells = known
  self.spellTabNames = tabNames
  self.scanInfo = info
  info.trade = {}
  for _, l in ipairs(tradeLinks) do
    local pi, res = self:ReadTradeLink(l)
    if pi then info.trade[pi] = res end
  end
  return info
end

-- Czy gracz zna recepturę. Odpowiedź pochodzi ze skanu (książka zaklęć,
-- IsSpellKnown, okno rzemiosła), więc filtrowanie listy nie odpytuje klienta.
function NR:IsKnown(sid)
  local kr = self.knownRecipes
  return (kr and kr[sid]) and true or false
end

-- Potwierdza pojedynczą recepturę poza skanem (nauka, tooltip przedmiotu).
function NR:MarkKnown(sid)
  if not D.R[sid] or self:IsKnown(sid) then return false end
  self.knownRecipes = self.knownRecipes or {}
  self.knownRecipes[sid] = true
  self:SaveKnown()
  self:RefreshAfterScan()
  return true
end

-- Komunikat "You have learned how to create a new item: %s." przychodzi zaraz po
-- nauce receptury, także przy zamkniętym oknie rzemiosła. Wzorzec budujemy
-- z tekstu klienta, więc działa w każdej wersji językowej.
local learnPattern
function NR:OnSystemMessage(msg)
  if type(msg) ~= "string" or type(ERR_LEARN_RECIPE_S) ~= "string" then return false end
  if not learnPattern then
    local p = gsub(ERR_LEARN_RECIPE_S, "%%%d?%$?s", "\1")
    p = gsub(p, "[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")
    learnPattern = "^" .. gsub(p, "\1", "(.+)") .. "$"
  end
  local name = match(msg, learnPattern)
  if not name then return false end
  self:ScheduleScan(0.5) -- link profesji rozstrzygnie na pewno
  name = match(name, "|h%[(.-)%]|h") or name
  local found
  for _, sid in ipairs(self:RecipeNameIndex()[self:Normalize(name)] or {}) do
    if self:HasProfession(D.R[sid].p) and not self:IsKnown(sid) then
      -- kilka receptur o tej samej nazwie: nie zgadujemy, rozstrzygnie okno rzemiosła
      if found then return false end
      found = sid
    end
  end
  return found ~= nil and self:MarkKnown(found)
end

-- Indeks: znormalizowana nazwa receptury -> { sid, ... }. Nazwy pochodzą
-- z klienta (GetSpellInfo), a gdy klient ich nie zna — z bazy. Budowany raz,
-- leniwie, dopiero gdy zajdzie potrzeba dopasowania po nazwie.
function NR:RecipeNameIndex()
  local ix = self.recipeNameIndex
  if ix then return ix end
  ix = {}
  for sid in pairs(D.R) do
    local n = self:GetNormalizedRecipeName(sid)
    if n ~= "" then
      local l = ix[n]
      if not l then l = {}; ix[n] = l end
      tinsert(l, sid)
    end
  end
  self.recipeNameIndex = ix
  return ix
end

-- Wiersz okna rzemiosła, który klient sam oznacza jako nieznaną recepturę.
-- Stockowy klient 3.3.5a takich wierszy nie pokazuje (okno listuje wyłącznie
-- receptury gracza), ale zmodyfikowany klient albo serwer może je dodać do
-- listy. Taki wiersz nie jest dowodem, że gracz zna recepturę, więc go nie
-- oznaczamy — trafia tylko do diagnostyki.
local function isUnlearnedTradeRow(skillType)
  if type(skillType) ~= "string" then return false end
  local t = lower(skillType)
  return match(t, "unlearn") ~= nil
    or match(t, "unknown") ~= nil
    or match(t, "not[_ ]?known") ~= nil
    or match(t, "not learned") ~= nil
end

-- Klient podaje tylko wiersze WIDOCZNE w oknie rzemiosła: zwinięte grupy, pole
-- "Have Materials", wyszukiwarka i filtry ukrywają receptury także przed skanem.
-- Na czas pełnego skanu odsłaniamy wszystko, a do `undo` trafiają funkcje, które
-- przywracają ustawienia gracza (także gdy odsłanianie przerwie błąd).
local function unfoldTradeSkill(undo)
  local function change(set, new, old, old2)
    if not set then return end
    set(new, old2 and 0 or nil)
    tinsert(undo, 1, function() set(old, old2) end)
  end

  local box = TradeSkillFrameAvailableFilterCheckButton
  if box and box:GetChecked() then change(TradeSkillOnlyShowMakeable, false, true) end
  local text = GetTradeSkillItemNameFilter and GetTradeSkillItemNameFilter()
  if text and text ~= "" then change(SetTradeSkillItemNameFilter, "", text) end
  if GetTradeSkillItemLevelFilter then
    local lo, hi = GetTradeSkillItemLevelFilter()
    lo, hi = tonumber(lo) or 0, tonumber(hi) or 0
    if lo > 0 or hi > 0 then change(SetTradeSkillItemLevelFilter, 0, lo, hi) end
  end

  -- listy rozwijane: indeks 0 = "wszystko", dalej kolejne pozycje
  local function dropdown(list, get, set)
    if not (list and get and set) or get(0) then return end
    for i = 1, select("#", list()) do
      if get(i) then
        set(0, 1, 1)
        tinsert(undo, 1, function() set(i, 1, 1) end)
        return
      end
    end
  end
  dropdown(GetTradeSkillSubClasses, GetTradeSkillSubClassFilter, SetTradeSkillSubClassFilter)
  dropdown(GetTradeSkillInvSlots, GetTradeSkillInvSlotFilter, SetTradeSkillInvSlotFilter)

  if ExpandTradeSkillSubClass and CollapseTradeSkillSubClass then
    local collapsed = {}
    for i = GetNumTradeSkills(), 1, -1 do
      local name, kind, _, isExpanded = GetTradeSkillInfo(i)
      if kind == "header" and not isExpanded and name then
        collapsed[name] = true
        ExpandTradeSkillSubClass(i)
      end
    end
    if next(collapsed) then
      tinsert(undo, 1, function()
        for i = GetNumTradeSkills(), 1, -1 do
          local name, kind = GetTradeSkillInfo(i)
          if kind == "header" and collapsed[name] then CollapseTradeSkillSubClass(i) end
        end
      end)
    end
  end
end

-- Skan otwartego okna rzemiosła (Blizzard_TradeSkillUI, 3.3.5a).
--
-- Pełny skan (z odsłonięciem listy) robimy raz na otwarcie okna albo zmianę
-- profesji i na żądanie (/nr scan). Kolejne aktualizacje czytają to, co widać:
-- inaczej skan walczyłby z filtrami, które gracz właśnie ustawia.
--
-- Okno pokazuje wyłącznie receptury, które gracz ma, więc jest to źródło
-- niezależne od książki zaklęć i od IsSpellKnown. Wiersze czytamy po kolei:
--   1. GetTradeSkillRecipeLink(i) — link "enchant:"/"spell:" z ID zaklęcia,
--   2. GetTradeSkillItemLink(i)   — link wytwarzanego przedmiotu; przy kilku
--      recepturach robiących ten sam przedmiot rozstrzyga nazwa wiersza,
--   3. nazwa wiersza              — ostatnia deska ratunku.
-- Wiersze-nagłówki (skillType == "header") pomijamy, a okno cudzej profesji
-- (IsTradeSkillLinked) w całości — to nie są receptury gracza. Pomijamy też
-- wiersze oznaczone przez klienta jako nieznane receptury (isUnlearnedTradeRow)
-- oraz całe okno, które nie podaje nazwy profesji (GetTradeSkillLine zwraca
-- wtedy "UNKNOWN", a wiersze bywają nieaktualne).
function NR:ScanTradeSkill()
  local info = {
    open = false, linked = false, unready = false,
    rows = 0, headers = 0, collapsed = 0,
    unlearned = 0, byLink = 0, byItem = 0, byName = 0,
    skill = nil, rank = nil, maxRank = nil, filters = nil,
  }
  self.tradeInfo = info
  if not (GetNumTradeSkills and GetTradeSkillInfo) then return info end

  if IsTradeSkillLinked then
    local ok, linked = pcall(IsTradeSkillLinked)
    if ok and linked then
      info.linked = true
      return info
    end
  end

  local function countRows()
    local ok, v = pcall(GetNumTradeSkills)
    return math.min(ok and tonumber(v) or 0, 2048)
  end

  -- GetTradeSkillLine() zwraca "UNKNOWN", gdy okno rzemiosła nie jest otwarte
  -- albo jeszcze nie jest gotowe (np. w trakcie ładowania). Wiersze bywają
  -- wtedy nieaktualne, więc nie oznaczamy nic i nic nie zapisujemy.
  local okL, name, rank, maxRank
  if GetTradeSkillLine then
    okL, name, rank, maxRank = pcall(GetTradeSkillLine)
  end
  if not okL or type(name) ~= "string" or name == "" or lower(name) == "unknown" then
    info.unready = countRows() > 0
    return info
  end

  -- odsłaniamy PRZED liczeniem wierszy: filtr potrafi ukryć je wszystkie
  local undo = {}
  local function restore()
    for _, fn in ipairs(undo) do pcall(fn) end
  end
  if self.tradeFull or self.tradeFullName ~= name then
    self.tradeFull, self.tradeFullName = nil, name
    pcall(unfoldTradeSkill, undo)
  end
  local n = countRows()
  if n <= 0 then
    restore()
    return info
  end
  info.open = true
  info.skill, info.rank, info.maxRank = name, tonumber(rank), tonumber(maxRank)
  local profIdx = self:FindProfession(name)

  local recipes = self.knownRecipes or {}
  self.knownRecipes = recipes
  local idx = self.idx

  -- Kandydaci z indeksu: jeden -> bierzemy; kilku -> rozstrzyga nazwa wiersza,
  -- a gdy nazwa nie wyłania jednego, nie zgadujemy (zwracamy 0).
  local function markCandidates(list, rowName)
    if type(list) ~= "table" or #list == 0 then return 0 end
    if #list == 1 then
      recipes[list[1]] = true
      return 1
    end
    if type(rowName) == "string" and rowName ~= "" then
      local want = self:Normalize(rowName)
      local picked
      for _, sid in ipairs(list) do
        if self:GetNormalizedRecipeName(sid) == want then
          if picked then return 0 end
          picked = sid
        end
      end
      if picked then
        recipes[picked] = true
        return 1
      end
    end
    return 0
  end

  -- Link receptury zawsze niesie ID zaklęcia. ID spoza bazy nie może oznaczyć
  -- innej receptury, która przypadkiem ma taki numer ulepszenia.
  local function markID(id)
    if not id or not D.R[id] then return 0 end
    recipes[id] = true
    return 1
  end

  local function markCrafted(itemID, rowName)
    if not itemID then return 0 end
    return markCandidates(idx and idx.craftRecipes[itemID], rowName)
  end

  -- Dopasowanie po nazwie wiersza ma sens tylko wtedy, gdy wiemy, którą
  -- profesję pokazuje okno — inaczej nazwa mogłaby trafić w recepturę innej
  -- profesji.
  local function markByName(rowName)
    if not profIdx then return 0 end
    if type(rowName) ~= "string" or rowName == "" then return 0 end
    local list = self:RecipeNameIndex()[self:Normalize(rowName)]
    if not list then return 0 end
    local got = 0
    for _, sid in ipairs(list) do
      local r = D.R[sid]
      if r and r.p == profIdx then
        recipes[sid] = true
        got = got + 1
      end
    end
    return got
  end

  for i = 1, n do
    local ok, name, skillType, _, isExpanded = pcall(GetTradeSkillInfo, i)
    if ok and name then
      if skillType == "header" then
        info.headers = info.headers + 1
        if not isExpanded then info.collapsed = info.collapsed + 1 end
      elseif isUnlearnedTradeRow(skillType) then
        info.unlearned = info.unlearned + 1
      else
        info.rows = info.rows + 1
        local got = 0
        if GetTradeSkillRecipeLink then
          local okR, link = pcall(GetTradeSkillRecipeLink, i)
          if okR and type(link) == "string" then
            got = markID(linkNumber(link, "enchant") or linkNumber(link, "spell"))
            if got == 0 then got = markCrafted(linkNumber(link, "item"), name) end
            if got > 0 then info.byLink = info.byLink + 1 end
          end
        end
        if got == 0 and GetTradeSkillItemLink then
          local okI, ilink = pcall(GetTradeSkillItemLink, i)
          if okI and type(ilink) == "string" then
            got = markCrafted(linkNumber(ilink, "item"), name)
            if got > 0 then info.byItem = info.byItem + 1 end
          end
        end
        if got == 0 then
          got = markByName(name)
          if got > 0 then info.byName = info.byName + 1 end
        end
      end
    end
  end

  -- Filtry okna zawężają listę, więc i nasz skan — czytamy je do diagnostyki.
  local f = {}
  if GetTradeSkillItemNameFilter then
    local ok, v = pcall(GetTradeSkillItemNameFilter)
    if ok and type(v) == "string" and v ~= "" then tinsert(f, "nazwa=" .. v) end
  end
  if GetTradeSkillItemLevelFilter then
    local ok, v = pcall(GetTradeSkillItemLevelFilter)
    if ok and (tonumber(v) or 0) > 0 then tinsert(f, "poziom=" .. tostring(v)) end
  end
  -- filtr(0) = "wszystko zaznaczone" (Blizzard_TradeSkillUI.lua)
  if GetTradeSkillSubClassFilter then
    local ok, all = pcall(GetTradeSkillSubClassFilter, 0)
    if ok and not all then tinsert(f, "podklasa") end
  end
  if GetTradeSkillInvSlotFilter then
    local ok, all = pcall(GetTradeSkillInvSlotFilter, 0)
    if ok and not all then tinsert(f, "gniazdo") end
  end
  if #f > 0 then info.filters = concat(f, ", ") end
  restore()

  if GetTradeSkillListLink then
    local ok, link = pcall(GetTradeSkillListLink)
    if ok then self:ReadTradeLink(link) end
  end

  -- Własne okno rzemiosła jest też dowodem, że gracz ma tę profesję.
  if profIdx then
    self.myProfs = self.myProfs or {}
    self.myProfs[profIdx] = true
    if info.rank and info.rank > 0 then
      self.skills = self.skills or {}
      self.skills[profIdx] = info.rank
    end
    if info.maxRank then
      self.skillMax = self.skillMax or {}
      self.skillMax[profIdx] = info.maxRank
    end
  end

  return info
end

-- Wykrywa profesje gracza. Źródeł jest kilka, bo każde bywa niepełne:
--   * lista umiejętności (GetSkillLineInfo) — daje też poziom,
--   * zaklęcie profesji w książce (D.P[pi].s, np. 51304 "Alchemy"),
--   * link profesji w książce — też z poziomem,
--   * nazwa zakładki książki zaklęć,
--   * IsSpellKnown dla zaklęcia profesji.
function NR:ScanSkills()
  local skills, maxRanks, myProfs = {}, {}, {}
  local byName = {}
  local gather, hidden = {}, false   -- umiejętności dla zakładki „Zbieranie"
  local listed   -- profesje z pełnej listy umiejętności; nil = lista niepełna
  for pi, p in pairs(self.Data.P) do
    byName[self:Normalize(p.n)] = pi
    if GetSpellInfo then
      local nm = GetSpellInfo(p.s)
      if nm and nm ~= "" then byName[self:Normalize(nm)] = pi end
    end
  end

  if GetNumSkillLines and GetSkillLineInfo then
    -- Zwinięte nagłówki (np. "Professions") ukrywają swoje umiejętności. Rozwijamy
    -- je raz na sesję (i na /nr scan), bo każda zmiana wywołuje
    -- SKILL_LINES_CHANGED, czyli kolejny skan.
    local collapsed = {}
    for i = GetNumSkillLines() or 0, 1, -1 do
      local name, isHeader, isExpanded = GetSkillLineInfo(i)
      if isHeader and not isExpanded and name then
        if self.skillsUnfolded or not (ExpandSkillHeader and CollapseSkillHeader) then
          hidden = true
        else
          collapsed[name] = true
          ExpandSkillHeader(i)
        end
      end
    end

    for i = 1, GetNumSkillLines() or 0 do
      -- SkillFrame.lua: name, header, isExpanded, rank, numTempPoints, modifier, maxRank
      local name, isHeader, _, skillRank, tempPoints, modifier, skillMaxRank = GetSkillLineInfo(i)
      if name and name ~= "" and not isHeader then
        local pi = byName[self:Normalize(name)]
        local key = pi == 10 and "mine" or self.Gather:SkillKey(name)
        if key and (tonumber(skillRank) or 0) > 0 then
          gather[key] = { rank = tonumber(skillRank), max = tonumber(skillMaxRank) or 0,
            bonus = (tonumber(tempPoints) or 0) + (tonumber(modifier) or 0) }
        end
        if pi then
          local rank = tonumber(skillRank)
          -- skill line z rankiem 0 to porzucona profesja — nie zaliczamy jej
          -- do „moich profesji" (pozostałe źródła nadal ją wykrywają)
          if rank == nil or rank > 0 then
            skills[pi] = rank or 0
            maxRanks[pi] = skillMaxRank or 0
            myProfs[pi] = true
          end
        end
      end
    end

    if not hidden and (GetNumSkillLines() or 0) > 0 then
      listed = {}
      for pi in pairs(skills) do listed[pi] = true end
    end

    if next(collapsed) then
      self.skillsUnfolded = true
      for i = GetNumSkillLines() or 0, 1, -1 do
        local name, isHeader = GetSkillLineInfo(i)
        if isHeader and collapsed[name] then CollapseSkillHeader(i) end
      end
    elseif hidden then
      -- grupa nadal zwinięta: zostaje to, co odczytaliśmy wcześniej
      for pi, rank in pairs(self.skills or {}) do
        if not skills[pi] then
          skills[pi], maxRanks[pi] = rank, (self.skillMax or {})[pi]
          myProfs[pi] = true
        end
      end
    end
  end

  for pi, res in pairs(self.scanInfo and self.scanInfo.trade or {}) do
    if res.rank > 0 then
      myProfs[pi] = true
      if not skills[pi] then skills[pi], maxRanks[pi] = res.rank, res.maxRank end
    end
  end

  local ks = self.knownSpells
  if ks then
    for pi, p in pairs(self.Data.P) do
      if ks[p.s] then myProfs[pi] = true end
    end
  end

  local tabs = self.spellTabNames
  if tabs then
    for pi, p in pairs(self.Data.P) do
      if tabs[self:Normalize(p.n)] or tabs[self:Normalize(self:GetProfessionName(pi))] then
        myProfs[pi] = true
      end
    end
  end

  if IsSpellKnown then
    for pi, p in pairs(self.Data.P) do
      local ok, known = pcall(IsSpellKnown, p.s)
      if ok and known then myProfs[pi] = true end
    end
  end

  if hidden then
    for key, s in pairs(self.gatherSkills or {}) do
      if not gather[key] then gather[key] = s end
    end
  end
  self.gatherSkills = gather
  self.skills = skills
  self.skillMax = maxRanks
  self.myProfs = myProfs
  self:ForgetDropped(listed)
end

-- Porzucenie profesji usuwa jej receptury. Kasujemy je tylko wtedy, gdy profesja
-- BYŁA wcześniej na liście umiejętności tej postaci, a teraz pełna (niezwinięta)
-- lista jej nie zawiera: pusta albo niepełna lista niczego nie dowodzi.
function NR:ForgetDropped(listed)
  local key = self:CharKey()
  if not listed or not self.entered or not key or not self.db then return end
  self.db.profs = self.db.profs or {}
  local seen = self.db.profs[key] or {}
  self.db.profs[key] = seen
  for pi in pairs(self.Data.P) do
    if listed[pi] then
      seen[pi] = true
    elseif seen[pi] and not self.myProfs[pi] then
      seen[pi] = nil
      for _, sid in ipairs(self.idx.profRecipes[pi] or {}) do
        forgetRecipe(self, sid)
      end
    end
  end
end

function NR:HasProfession(pi)
  if not pi or pi == 0 then return true end
  if self.myProfs and self.myProfs[pi] then return true end
  local sk = self.skills
  return (sk ~= nil and sk[pi] ~= nil) or false
end

function NR:MyProfs()
  local out = {}
  for pi in pairs(self.Data.P) do
    if self:HasProfession(pi) then tinsert(out, pi) end
  end
  sort(out)
  return out
end

function NR:ScanAll()
  self:ScanSpellbook()
  self:ScanSkills()
  self:ScanTradeSkill()
  self:SaveKnown()
end

-- Ponowka, gdy skany nic nie znalazły: książka zaklęć albo okno rzemiosła
-- mogły być gotowe dopiero po pierwszym otwarciu przez gracza.
function NR:RescanIfEmpty()
  local kr = self.knownRecipes
  if kr and next(kr) then return false end
  self:ScanAll()
  return true
end

-- ---------------------------------------------------------------------------
-- trwałość znanych receptur (SavedVariables, osobno dla każdej postaci)
-- ---------------------------------------------------------------------------
-- Potwierdzone trafienia zapisujemy w NavigatorRecDB.known[<postać>-<serwer>]. Zapis jest osobny dla
-- każdej postaci, bo SavedVariables addona są wspólne dla całego konta.
-- Do zapisu trafiają wyłącznie receptury potwierdzone po ID (IsSpellKnown,
-- linki książki i profesji, okno rzemiosła), komunikatem klienta o nauce albo napisem
-- "Already known" na przedmiocie uczącym.
-- Receptury porzuconej profesji usuwa NR:ForgetDropped, a błędne NR:ReadTradeLink.

function NR:CharKey()
  if not UnitName then return nil end
  local ok, name = pcall(UnitName, "player")
  if not ok or type(name) ~= "string" or name == "" then return nil end
  local realm = ""
  if GetRealmName then
    local okR, r = pcall(GetRealmName)
    if okR and type(r) == "string" then realm = r end
  end
  return name .. "-" .. realm
end

function NR:LoadKnown()
  local key = self:CharKey()
  if not key then return false end
  if self.knownKey == key then return false end
  self.knownKey = key
  local db = self.db
  if not db or type(db.known) ~= "table" then return false end
  local store = db.known[key]
  if type(store) ~= "table" or type(store.r) ~= "table" then return false end
  local recipes = self.knownRecipes or {}
  self.knownRecipes = recipes
  local n = 0
  for sid in pairs(store.r) do
    if D.R[sid] then
      recipes[sid] = true
      n = n + 1
    end
  end
  return n > 0
end

function NR:SaveKnown()
  local key = self.knownKey or self:CharKey()
  if not key or not self.db then return false end
  self.knownKey = key
  local db = self.db
  if type(db.known) ~= "table" then db.known = {} end
  local recipes = self.knownRecipes
  if type(recipes) ~= "table" then return false end
  local store = db.known[key]
  if type(store) ~= "table" then store = {} end
  if type(store.r) ~= "table" then store.r = {} end
  store.v = D.meta and D.meta.version or nil
  local r = store.r
  local added = 0
  for sid in pairs(recipes) do
    if not r[sid] then
      r[sid] = true
      added = added + 1
    end
  end
  db.known[key] = store
  return added > 0
end

function NR:ClearKnown()
  self.knownRecipes = {}
  local key = self:CharKey()
  if self.db and type(self.db.known) == "table" and key then
    self.db.known[key] = nil
  end
  self.knownKey = key
end

function NR:KnownCounts()
  local n, stored = 0, 0
  for _ in pairs(self.knownRecipes or {}) do n = n + 1 end
  local key = self.knownKey or self:CharKey()
  local store = key and self.db and type(self.db.known) == "table" and self.db.known[key]
  if type(store) == "table" and type(store.r) == "table" then
    for _ in pairs(store.r) do stored = stored + 1 end
  end
  return n, stored
end

function NR:RefreshAfterScan()
  if self.layer and self.Map then self.Map:Update() end   -- kolory pinów zależą od umiejętności
  local gui = self.GUI
  if not gui or not gui.frame then return end
  gui:UpdateLabels()
  gui:RefreshList()
  if gui.selected or gui:Panel() then gui:RefreshDetails() end
end

-- Prosi serwer o aktualną książkę zaklęć i od razu ją skanuje. Książka bywa
-- gotowa dopiero po chwili od wejścia do świata, stąd ponowne skany.
function NR:RequestSpellbook()
  if UpdateSpells then pcall(UpdateSpells) end
  self:ScanAll()
end

-- SPELLS_CHANGED potrafi przyjść serią — skanujemy raz, z opóźnieniem.
function NR:ScheduleScan(delay)
  if self.scanPending then return end
  self.scanPending = true
  self:After(delay or 0.3, function()
    self.scanPending = false
    self:ScanAll()
    self:RefreshAfterScan()
  end)
end

function NR:PrintScan()
  local info = self.scanInfo or { tabs = 0, scanned = 0, linked = 0, api = 0, book = 0 }
  self:Printf(self:T("msg_scan_book"), info.tabs or 0, info.scanned or 0,
    info.linked or 0, info.book or 0)

  local links = {}
  for pi, res in pairs(info.trade or {}) do
    local name = self:GetProfessionName(pi)
    if res.chars ~= res.want then
      tinsert(links, format(self:T("msg_scan_links_len"), name, res.chars, res.want))
    else
      tinsert(links, name .. " " .. res.known)
    end
  end
  sort(links)
  self:Print(self:T("msg_scan_links") .. " " ..
    (#links > 0 and concat(links, ", ") or self:T("msg_scan_none")))

  local nR = 0
  for _ in pairs(D.R) do nR = nR + 1 end
  self:Printf(self:T("msg_scan_api"),
    IsSpellKnown and self:T("msg_scan_yes") or self:T("msg_scan_missing"),
    info.api or 0, nR)

  local ti = self.tradeInfo or {}
  if ti.linked then
    self:Print(self:T("msg_scan_trade_linked"))
  elseif ti.unready then
    self:Print(self:T("msg_scan_trade_unready"))
  elseif not ti.open then
    self:Print(self:T("msg_scan_trade_closed"))
  else
    self:Printf(self:T("msg_scan_trade"), tostring(ti.skill or "?"), ti.rows or 0,
      ti.byLink or 0, ti.byItem or 0, ti.byName or 0)
    if (ti.collapsed or 0) > 0 or ti.filters then
      self:Printf(self:T("msg_scan_trade_narrow"), tostring(ti.filters or "-"),
        ti.collapsed or 0)
    end
    if (ti.unlearned or 0) > 0 then
      self:Printf(self:T("msg_scan_trade_unlearned"), ti.unlearned)
    end
  end

  local nKnown, nAll = 0, 0
  local perProf = {}
  local profs = self:MyProfs()
  if self.idx then
    for _, list in pairs(self.idx.profRecipes) do
      for _, sid in ipairs(list) do
        nAll = nAll + 1
        if self:IsKnown(sid) then nKnown = nKnown + 1 end
      end
    end
    for _, pi in ipairs(profs) do
      local l = self.idx.profRecipes[pi]
      if l then
        local k = 0
        for _, sid in ipairs(l) do
          if self:IsKnown(sid) then k = k + 1 end
        end
        tinsert(perProf, self:GetProfessionName(pi) .. " " .. k .. "/" .. #l)
      end
    end
  end
  self:Printf(self:T("msg_scan_known"), nKnown, nAll)
  if #perProf > 0 then
    self:Print(self:T("msg_scan_per_prof") .. " " .. concat(perProf, ", "))
  end

  -- Próbka: czy klient w ogóle zna ID naszych receptur i co o nich mówi.
  -- Najpierw pierwsza receptura uznana za znaną, potem początek listy.
  local sample, inSample = {}, {}
  local function addSample(sid)
    if sid and not inSample[sid] and #sample < 3 then
      inSample[sid] = true
      tinsert(sample, sid)
    end
  end
  local lists = {}
  for _, pi in ipairs(profs) do
    local l = self.idx and self.idx.profRecipes[pi]
    if l then tinsert(lists, l) end
  end
  for _, l in ipairs(lists) do
    local found
    for _, sid in ipairs(l) do
      if self:IsKnown(sid) then found = sid break end
    end
    if found then
      addSample(found)
      break
    end
  end
  for _, l in ipairs(lists) do
    for i = 1, #l do
      if #sample >= 3 then break end
      addSample(l[i])
    end
    if #sample >= 3 then break end
  end
  for _, sid in ipairs(sample) do
    local clientName = GetSpellInfo and GetSpellInfo(sid)
    local known = false
    if IsSpellKnown then
      local ok, k = pcall(IsSpellKnown, sid)
      known = (ok and k) and true or false
    end
    local slot
    if FindSpellBookSlotByID then
      local ok, s = pcall(FindSpellBookSlotByID, sid)
      if ok then slot = s end
    end
    self:Printf(self:T("msg_scan_sample"), sid,
      tostring(clientName or self:GetRecipeName(sid)),
      clientName and self:T("msg_scan_src_client") or self:T("msg_scan_src_db"),
      known and self:T("msg_scan_yes") or self:T("msg_scan_no"),
      tostring(slot or "-"))
  end

  if nKnown == 0 and #profs > 0 then
    self:Print(self:T("msg_scan_hint"))
  end

  local names = {}
  for _, pi in ipairs(profs) do
    local rank = self.skills and self.skills[pi]
    tinsert(names, self:GetProfessionName(pi) .. (rank and (" " .. tostring(rank)) or ""))
  end
  self:Print(self:T("msg_scan_profs") .. " " ..
    (#names > 0 and concat(names, ", ") or self:T("msg_scan_none")))
end

function NR:SkillColor(profIdx, sid)
  local r = self.Data.R[sid]
  if not r then return 1, 1, 1 end
  local my = self.skills and self.skills[profIdx]
  if not my then return 1, 1, 1 end
  if r.z and my >= r.z then return 0.62, 0.62, 0.62 end
  if r.g and my >= r.g then return 0.25, 0.85, 0.25 end
  if r.y and my >= r.y then return 1.0, 0.85, 0.0 end
  if r.s and my >= r.s then return 1.0, 0.5, 0.0 end
  return 1.0, 0.25, 0.25
end

-- ---------------------------------------------------------------------------
-- źródła: koszty, skróty
-- ---------------------------------------------------------------------------

function NR:FormatMoney(copper)
  if not copper or copper <= 0 then return self:T("free") end
  if GetCoinTextureString then
    local ok, s = pcall(GetCoinTextureString, copper, 10)
    if ok and s and s ~= "" then return s end
  end
  local g = floor(copper / 10000)
  local s = floor((copper % 10000) / 100)
  local c = copper % 100
  local out = ""
  if g > 0 then out = out .. g .. "g " end
  if s > 0 then out = out .. s .. "s " end
  if c > 0 or out == "" then out = out .. c .. "c" end
  return out
end

function NR:GetTrainerCost(nid, sid)
  local r = self.Data.R[sid]
  local m, l = (r and r.tm) or 0, (r and r.tl) or 0
  local exc = self.Data.TE and self.Data.TE[nid]
  if exc then
    for _, e in ipairs(exc) do
      if e.s == sid then
        m, l = e.m or 0, e.l or 0
        break
      end
    end
  end
  return m, l
end

function NR:GetVendorEntry(nid, sid)
  local r = self.Data.R[sid]
  local n = self.Data.N[nid]
  if not r or not n or not n.v or not r.i then return nil end
  local fallback
  for _, e in ipairs(n.v) do
    for _, item in ipairs(r.i) do
      if e.i == item then
        if not fallback then fallback = e end
        if (e.e or 0) == 0 then return e end
      end
    end
  end
  return fallback
end

function NR:SourceSummary(sid)
  local r = self.Data.R[sid]
  if not r then return self:T("tt_none") end
  local parts = {}
  local function add(n, key)
    if n and n > 0 then tinsert(parts, format("%s (%d)", self:T(key), n)) end
  end
  add(r.v and #r.v or 0, "tt_vendor")
  add(r.t and #r.t or 0, "tt_trainer")
  add(r.dn or (r.d and #r.d) or 0, "tt_drop")
  add(r.q and #r.q or 0, "tt_quest")
  if r.x then tinsert(parts, self:T("tt_discover")) end
  if r.b then tinsert(parts, self:T("tt_basic")) end
  if #parts == 0 then return self:T("tt_none") end
  return table.concat(parts, ", ")
end

function NR:FactionName(fid)
  if GetFactionInfoByID then
    local name = GetFactionInfoByID(fid)
    if name and name ~= "" then return self:Plain(name) end
  end
  local f = self.Data.F[fid]
  if f then return self:Plain(f) end
  return "#" .. tostring(fid)
end

function NR:StandingName(fid, rank)
  if GetFactionInfoByID then
    local _, _, _, _, _, rankName = GetFactionInfoByID(fid)
    if rankName and rankName ~= "" then return self:Plain(rankName) end
  end
  local L = self.L or self.Locales.pl
  local st = L and L.standings
  local s = st and st[rank]
  if s then return self:Plain(s) end
  return "#" .. tostring(rank)
end

function NR:GetNPCIcon(nid)
  local pi = self.idx.npcProf[nid]
  if pi then return self:GetProfessionIcon(pi) end
  return DEFAULT_ICON
end

function NR:GetNPCColor(nid)
  local i = self.idx
  local v, t, q = i.npcVendor[nid], i.npcTrainer[nid], i.npcQuest[nid]
  local n = (v and 1 or 0) + (t and 1 or 0) + (q and 1 or 0)
  if n > 1 then return 0.85, 0.85, 0.92 end
  if v then return 1.0, 0.78, 0.1 end
  if t then return 0.3, 0.6, 1.0 end
  if q then return 0.35, 0.85, 0.35 end
  return 0.7, 0.7, 0.7
end

-- ---------------------------------------------------------------------------
-- zdarzenia, inicjalizacja, polecenia
-- ---------------------------------------------------------------------------

function NR:OnEvent(event, arg1)
  if event == "ADDON_LOADED" then
    if arg1 == addonName then self:Init() end
  elseif event == "PLAYER_ENTERING_WORLD" then
    self.entered = true
    self:LoadKnown()
    self:RequestSpellbook()
    self:TrackZone()
    self:RefreshAfterScan()
    -- książka zaklęć bywa gotowa dopiero po chwili od wejścia do świata
    self:After(2, function() self:ScanAll(); self:RefreshAfterScan() end)
    self:After(6, function() self:ScanAll(); self:RefreshAfterScan() end)
  elseif event == "ZONE_CHANGED" or event == "ZONE_CHANGED_INDOORS" or event == "ZONE_CHANGED_NEW_AREA" then
    self:TrackZone()
    if self.Map then self.Map:Update() end
  elseif event == "SKILL_LINES_CHANGED" then
    self:ScheduleScan(0.2)
  elseif event == "LEARNED_SPELL_IN_TAB" or event == "SPELLS_CHANGED"
    or event == "TRAINER_CLOSED" then
    self:ScheduleScan(0.2)
  elseif event == "TRADE_SKILL_SHOW" or event == "TRADE_SKILL_UPDATE"
    or event == "TRADE_SKILL_FILTER_UPDATE" then
    if event == "TRADE_SKILL_SHOW" then self.tradeFull = true end
    self:ScheduleScan(0.2)
  elseif event == "CHAT_MSG_SKILL" then
    self.Gather:OnSkillMessage(arg1)
  elseif event == "CHAT_MSG_SYSTEM" then
    self:OnSystemMessage(arg1)
  elseif event == "WORLD_MAP_UPDATE" then
    if self.Map then self.Map:Update() end
  end
end

function NR:Init()
  if self.inited then return end
  if not self.Data then
    self:Print(self:T("msg_no_data"))
    return
  end
  self.inited = true

  local db = NavigatorRecDB or {}
  NavigatorRecDB = db
  if db.mapMode == nil then db.mapMode = "all" end
  if db.showCoords == nil then db.showCoords = true end
  if db.tipBg == nil then db.tipBg = "auto" end
  if db.minimap == nil then db.minimap = { hide = false, angle = 200 } end
  if db.window == nil then db.window = {} end
  if db.filter == nil then db.filter = "all" end
  if db.gatherFilter == nil then db.gatherFilter = "points" end
  if db.trainFilter == nil then db.trainFilter = "all" end
  if db.sort == nil then db.sort = "skill" end
  if db.prof == nil then db.prof = 0 end
  if db.mode == nil then db.mode = "mine" end
  self.db = db

  self:BuildIndexes()
  self:LoadKnown()
  self:ScanAll()
  self:SetLanguage(db.lang or "pl")

  -- każdy moduł inicjalizujemy osobno: błąd jednego nie może wyłączyć reszty
  self:InitModule(self.Gather, "Gather")
  self:InitModule(self.Train, "Train")
  self:InitModule(self.Tooltip, "Tooltip")
  self:InitModule(self.Map, "Map")
  self:InitModule(self.GUI, "GUI")
  self:InitModule(self.Minimap, "Minimap")
  -- Książka zaklęć bywa gotowa dopiero po pierwszym otwarciu — łapiemy ten moment,
  -- żeby skan nie zostawał pusty do końca sesji.
  if SpellBookFrame and SpellBookFrame.HookScript then
    pcall(SpellBookFrame.HookScript, SpellBookFrame, "OnShow", function()
      NR:ScheduleScan(0.2)
    end)
  end
  self:TrackZone()
  self:Print(self:T("msg_loaded"))
end

function NR:PrintStats()
  local nR, nN, nI, nA = 0, 0, 0, 0
  for _ in pairs(D.R) do nR = nR + 1 end
  for _ in pairs(D.N) do nN = nN + 1 end
  for _ in pairs(D.I) do nI = nI + 1 end
  for _ in pairs(D.A) do nA = nA + 1 end
  self:Printf("receptur: %d, NPC: %d, przedmiotow: %d, obszarow: %d", nR, nN, nI, nA)
  self:Printf("baza: %s", (D.meta and D.meta.tdb) or "?")
end

function NR:PrintHelp()
  self:Print(self:T("help_title"))
  self:Print(self:T("help_open"))
  self:Print(self:T("help_prof"))
  self:Print(self:T("help_search"))
  self:Print(self:T("help_mode"))
  self:Print(self:T("help_gather"))
  self:Print(self:T("help_train"))
  self:Print(self:T("help_scan"))
  self:Print(self:T("help_known"))
  self:Print(self:T("help_map"))
  self:Print(self:T("help_coords"))
  self:Print(self:T("help_tipbg"))
  self:Print(self:T("help_lang"))
  self:Print(self:T("help_minimap"))
  self:Print(self:T("help_reset"))
  self:Print(self:T("help_stats"))
end

function NR:FindProfession(text)
  if not text or text == "" then return nil end
  local want = self:Normalize(text)
  for pi, p in pairs(self.Data.P) do
    if self:Normalize(p.n) == want then return pi end
    if self:Normalize(self:GetProfessionName(pi)) == want then return pi end
  end
  return nil
end

function NR:SlashCommand(msg)
  msg = msg or ""
  local cmd, rest = msg, nil
  local sp = string.find(msg, " ", 1, true)
  if sp then
    cmd = sub(msg, 1, sp - 1)
    rest = sub(msg, sp + 1)
  end
  cmd = lower(cmd or "")
  if rest and strtrim then rest = strtrim(rest) end
  if rest == "" then rest = nil end

  if cmd == "" or cmd == "toggle" or cmd == "show" or cmd == "open" then
    if self.GUI then self.GUI:Toggle() end
  elseif cmd == "help" or cmd == "?" or cmd == "pomoc" then
    self:PrintHelp()
  elseif cmd == "prof" or cmd == "profesja" then
    local pi = self:FindProfession(rest)
    if pi and self.GUI then
      self.GUI:Show()
      self.GUI:SelectProfession(pi)
    else
      self:Printf(self:T("msg_prof_not_found"), tostring(rest))
    end
  elseif cmd == "search" or cmd == "szukaj" then
    if self.GUI then
      self.GUI:Show()
      self.GUI:SetSearch(rest or "")
    end
  elseif cmd == "mode" or cmd == "tryb" then
    local mode = lower(rest or "")
    if mode == "all" or mode == "wszystkie" then
      mode = "all"
    elseif mode ~= "gather" and mode ~= "train" then
      mode = "mine"
    end
    if self.GUI then self.GUI:SetMode(mode) end
    self:Print(self:T("msg_mode") .. " " .. mode)
  elseif cmd == "gather" or cmd == "zbieranie" then
    self.Gather:Command(rest)
  elseif cmd == "train" or cmd == "nauka" then
    self.Train:Command(rest)
  elseif cmd == "scan" or cmd == "skan" then
    self.tradeFull, self.skillsUnfolded = true, nil
    self:RequestSpellbook()
    self:RefreshAfterScan()
    self:PrintScan()
  elseif cmd == "known" or cmd == "znane" then
    local arg = lower(rest or "")
    if arg == "clear" or arg == "wyczysc" then
      self:ClearKnown()
      self:Print(self:T("msg_known_cleared"))
    else
      local n, stored = self:KnownCounts()
      self:Printf(self:T("msg_known_count"), n, stored)
    end
  elseif cmd == "map" then
    local mode = lower(rest or "all")
    if mode ~= "all" and mode ~= "sel" and mode ~= "off" then mode = "all" end
    self.db.mapMode = mode
    if self.Map then
      self.Map:UpdateModeButton()
      self.Map:Update()
    end
    self:Print(self:T("msg_map_mode") .. " " .. mode)
  elseif cmd == "coords" then
    local on = not (lower(rest or "on") == "off")
    self.db.showCoords = on
    if self.Map then self.Map:UpdateCoords() end
    self:Print(self:T(on and "msg_coords_on" or "msg_coords_off"))
  elseif cmd == "tipbg" or cmd == "tlo" then
    local mode = lower(rest or "")
    if mode == "auto" or mode == "on" or mode == "off" then
      if self.db then self.db.tipBg = mode end
      if self.Tooltip then self.Tooltip:RefreshBackdrops() end
    elseif rest then
      self:Print(self:T("help_tipbg"))
    end
    if self.Tooltip then self.Tooltip:PrintBackdropState() end
  elseif cmd == "lang" or cmd == "jezyk" then
    local lang = lower(rest or "")
    if lang ~= "en" and lang ~= "pl" then
      lang = (self.lang == "pl") and "en" or "pl"
    end
    self:SetLanguage(lang)
    self:Print(self:T("msg_lang") .. " " .. lang)
  elseif cmd == "minimap" then
    if self.Minimap then
      self.Minimap:Toggle()
    end
  elseif cmd == "reset" then
    self.db.window = {}
    if self.GUI then self.GUI:RestorePos() end
    self:Print(self:T("msg_reset"))
  elseif cmd == "stats" then
    self:PrintStats()
  else
    self:PrintHelp()
  end
end

SLASH_NAVIGATORREC1 = "/nr"
SLASH_NAVIGATORREC2 = "/navigatorrec"
SlashCmdList["NAVIGATORREC"] = function(msg)
  NR:SlashCommand(msg)
end

local eventFrame = CreateFrame("Frame")
eventFrame:RegisterEvent("ADDON_LOADED")
eventFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
eventFrame:RegisterEvent("ZONE_CHANGED")
eventFrame:RegisterEvent("ZONE_CHANGED_INDOORS")
eventFrame:RegisterEvent("ZONE_CHANGED_NEW_AREA")
eventFrame:RegisterEvent("SKILL_LINES_CHANGED")
eventFrame:RegisterEvent("LEARNED_SPELL_IN_TAB")
eventFrame:RegisterEvent("SPELLS_CHANGED")
eventFrame:RegisterEvent("TRAINER_CLOSED")
eventFrame:RegisterEvent("TRADE_SKILL_SHOW")
eventFrame:RegisterEvent("TRADE_SKILL_UPDATE")
eventFrame:RegisterEvent("TRADE_SKILL_FILTER_UPDATE")
eventFrame:RegisterEvent("CHAT_MSG_SYSTEM")
eventFrame:RegisterEvent("CHAT_MSG_SKILL")
eventFrame:RegisterEvent("WORLD_MAP_UPDATE")
eventFrame:SetScript("OnEvent", function(self, event, ...)
  NR:OnEvent(event, ...)
end)
