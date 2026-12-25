-- NavigatorRec — rdzeń: dostęp do bazy, indeksy, narzędzia pomocnicze.
-- Wszystkie pliki addona współdzielą tabelę `ns` (drugi argument vararg).
local addonName, ns = ...

local NR = ns
NR.name = addonName
NR.version = "1.0.0"

local D = NavigatorRec_Data
NR.Data = D

local tinsert, tremove, sort = table.insert, table.remove, table.sort
local format, lower, gsub, sub, byte = string.format, string.lower, string.gsub, string.sub, string.byte
local sqrt, floor = math.sqrt, math.floor

local DEFAULT_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"
NR.DEFAULT_ICON = DEFAULT_ICON

-- ---------------------------------------------------------------------------
-- teksty i komunikaty
-- ---------------------------------------------------------------------------

function NR:T(key, ...)
  local L = self.L or (self.Locales and self.Locales.pl)
  local s = L and L[key]
  if s == nil and self.Locales and self.Locales.en then
    s = self.Locales.en[key]
  end
  if s == nil then return key end
  if select("#", ...) > 0 then
    local ok, res = pcall(format, s, ...)
    if ok then return res end
  end
  return s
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

-- Pojedynczy przebieg gsub po wielobajtowych sekwencjach UTF-8 (Lua 5.1 nie
-- zna alternatywy w wzorcach, więc mapujemy całe sekwencje przez funkcję).
function NR:Normalize(text)
  if not text then return "" end
  text = gsub(text, "[\194-\244][\128-\191]+", function(ch)
    return DIACRITICS[ch] or ch
  end)
  return lower(text)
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
          if not ok then NR:Print("Błąd: " .. tostring(err)) end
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
  if cn then return cn end
  return a.n or self:T("zone_unknown")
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
  if wid ~= self.playerAreaID and wid ~= self.currentAreaID then return nil end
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
    if nm and nm ~= "" then return nm end
  end
  if it and it.n then return it.n end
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

function NR:GetRecipeIcon(sid)
  local r = self.Data.R[sid]
  local tex
  if GetSpellTexture then tex = GetSpellTexture(sid) end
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
    if nm and nm ~= "" then return nm end
  end
  return p.n
end

function NR:GetProfessionIcon(pi)
  local p = self.Data.P[pi]
  if p and GetSpellTexture then
    local t = GetSpellTexture(p.s)
    if t then return t end
  end
  return DEFAULT_ICON
end

function NR:ItemCached(itemID)
  if not GetItemInfo then return true end
  return GetItemInfo(itemID) ~= nil
end

-- Dociąga dane przedmiotu z serwera (sztuczka z tooltipem).
local cacheTip
function NR:RequestItem(itemID)
  if not itemID or self:ItemCached(itemID) then return end
  if not GameTooltip then return end
  if not cacheTip then
    local ok, tip = pcall(CreateFrame, "GameTooltip", "NavigatorRecCacheTooltip", UIParent, "GameTooltipTemplate")
    if not ok or not tip then return end
    cacheTip = tip
    if cacheTip.SetOwner then pcall(cacheTip.SetOwner, cacheTip, UIParent, "ANCHOR_NONE") end
  end
  pcall(cacheTip.SetHyperlink, cacheTip, "item:" .. itemID)
end

-- ---------------------------------------------------------------------------
-- stan gracza
-- ---------------------------------------------------------------------------

function NR:IsKnown(sid)
  if IsSpellKnown then
    local ok, known = pcall(IsSpellKnown, sid)
    if ok and known then return true end
  end
  return false
end

function NR:ScanSkills()
  local skills = {}
  if not (GetNumSkillLines and GetSkillLineInfo) then
    self.skills = skills
    return
  end
  local byName = {}
  for pi, p in pairs(self.Data.P) do
    byName[p.n] = pi
    if GetSpellInfo then
      local nm = GetSpellInfo(p.s)
      if nm and nm ~= "" then byName[nm] = pi end
    end
  end
  local n = GetNumSkillLines() or 0
  for i = 1, n do
    local name, isHeader, _, skillRank = GetSkillLineInfo(i)
    if name and name ~= "" and not isHeader then
      local pi = byName[name]
      if pi then skills[pi] = skillRank or 0 end
    end
  end
  self.skills = skills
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
    if name and name ~= "" then return name end
  end
  local f = self.Data.F[fid]
  return f or ("#" .. tostring(fid))
end

function NR:StandingName(fid, rank)
  if GetFactionInfoByID then
    local _, _, _, _, _, rankName = GetFactionInfoByID(fid)
    if rankName and rankName ~= "" then return rankName end
  end
  local L = self.L or self.Locales.pl
  local st = L and L.standings
  return (st and st[rank]) or ("#" .. tostring(rank))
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
    self:ScanSkills()
    self:TrackZone()
  elseif event == "ZONE_CHANGED" or event == "ZONE_CHANGED_INDOORS" or event == "ZONE_CHANGED_NEW_AREA" then
    self:TrackZone()
    if self.Map then self.Map:Update() end
  elseif event == "SKILL_LINES_CHANGED" then
    self:ScanSkills()
    if self.GUI then self.GUI:RefreshList() end
  elseif event == "LEARNED_SPELL_IN_TAB" or event == "SPELLS_CHANGED" then
    if self.GUI then self.GUI:RefreshList() end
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
  if db.minimap == nil then db.minimap = { hide = false, angle = 200 } end
  if db.window == nil then db.window = {} end
  if db.filter == nil then db.filter = "all" end
  if db.sort == nil then db.sort = "skill" end
  if db.prof == nil then db.prof = 0 end
  self.db = db

  self:BuildIndexes()
  self:ScanSkills()
  self:SetLanguage(db.lang or "pl")

  if self.Tooltip then self.Tooltip:Init() end
  if self.Map then self.Map:Init() end
  if self.GUI then self.GUI:Init() end
  if self.Minimap then self.Minimap:Init() end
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
  self:Print(self:T("help_map"))
  self:Print(self:T("help_coords"))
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
eventFrame:RegisterEvent("WORLD_MAP_UPDATE")
eventFrame:SetScript("OnEvent", function(self, event, ...)
  NR:OnEvent(event, ...)
end)
