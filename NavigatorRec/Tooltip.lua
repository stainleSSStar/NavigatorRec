-- NavigatorRec — informacje o recepturach w tooltipach przedmiotów i zaklęć.
local addonName, ns = ...
local NR = ns
local D = NR.Data

local Tooltip = {}
NR.Tooltip = Tooltip

local format = string.format
local match, sub = string.match, string.sub
local tinsert = table.insert

-- Wyciąga ID z linku. Czytamy wyłącznie postać "|H<typ>:<id>" (tak wygląda
-- prawdziwy link w kliencie) albo link bez otoczki ("item:1234"), żeby nigdy
-- nie dopasować się do tekstu nazwy przedmiotu.
local function linkID(link, kind)
  if type(link) ~= "string" then return nil end
  local id = match(link, "|H" .. kind .. ":(%d+)")
  if not id and sub(link, 1, #kind + 1) == kind .. ":" then
    id = match(link, "^" .. kind .. ":(%d+)")
  end
  return tonumber(id)
end

-- Zwraca (ID przedmiotu, ID zaklęcia, ID z linku "enchant:") znalezione w linku.
-- Uwaga: w 3.3.5a link "enchant:" niesie ID ZAKLĘCIA receptury, a nie ID
-- ulepszenia (SpellItemEnchantment) — tak samo robi ARL, który wynik
-- GetTradeSkillRecipeLink szuka w RecipeList kluczowanym ID zaklęcia.
local function idsFromLink(link)
  return linkID(link, "item"), linkID(link, "spell"), linkID(link, "enchant")
end

-- Rozwiązuje numer z linku "enchant:": najpierw jako ID zaklęcia receptury
-- (tak zwraca klient), a dopiero gdy to nie receptura — jako ID ulepszenia
-- z bazy. Kolejność jest istotna: w bazie jest 17 kolizji, gdzie ID ulepszenia
-- jest jednocześnie ID cudzej receptury.
local function recipesFromEnchantID(enchantID)
  if not enchantID then return nil end
  if D.R[enchantID] then return { enchantID } end
  local idx = NR.idx
  return idx and idx.enchantRecipes[enchantID] or nil
end

local function addRecipeLines(tt, sid)
  local r = D.R[sid]
  if not r then return end
  tt:AddLine(" ")
  tt:AddLine(format(NR:T("tt_recipe"), NR:GetRecipeName(sid)), 1, 0.82, 0)
  if r.c then
    tt:AddLine(format(NR:T("tt_crafts"), NR:GetItemName(r.c)), 1, 1, 1)
  end
  if r.s then
    tt:AddLine(format(NR:T("tt_req"), r.s), 1, 1, 1)
  end
  tt:AddLine(format(NR:T("tt_sources"), NR:SourceSummary(sid)), 0.7, 0.9, 1)
  tt:AddLine(NR:T("tt_alt"), 0.5, 0.5, 0.5)
end

local function addCraftedLines(tt, sid)
  local r = D.R[sid]
  if not r then return end
  local skill = r.s and tostring(r.s) or NR:T("req_unknown")
  tt:AddLine(" ")
  tt:AddLine(format(NR:T("tt_made_by"), NR:GetProfessionName(r.p), skill), 0.7, 0.9, 1)
  tt:AddLine(format(NR:T("tt_sources"), NR:SourceSummary(sid)), 0.7, 0.9, 1)
  tt:AddLine(NR:T("tt_alt"), 0.5, 0.5, 0.5)
end

-- Klient sam dopisuje "Already known" do przedmiotu uczącego receptury, którą
-- gracz zna — to potwierdzenie niezależne od okna rzemiosła.
local function saysKnown(tt)
  if not ITEM_SPELL_KNOWN or not (tt.GetName and tt.NumLines) then return false end
  local name = tt:GetName()
  if not name then return false end
  for i = 2, tt:NumLines() do
    local fs = _G[name .. "TextLeft" .. i]
    if fs and fs:GetText() == ITEM_SPELL_KNOWN then return true end
  end
  return false
end

local function addLines(self, itemID, spellID, enchantID)
  local idx = NR.idx
  if not idx then return end
  if itemID then
    local sids = idx.itemRecipes[itemID]
    if sids then
      if saysKnown(self) then
        for i = 1, #sids do NR:MarkKnown(sids[i]) end
      end
      for i = 1, math.min(#sids, 3) do addRecipeLines(self, sids[i]) end
      return
    end
    local cs = idx.craftRecipes[itemID]
    if cs then
      for i = 1, math.min(#cs, 3) do addCraftedLines(self, cs[i]) end
    end
  elseif spellID or enchantID then
    -- Zaklęcie ma pierwszeństwo, ale gdy link zaklęcia nie jest recepturą
    -- (np. obca ranga albo inne ID niż w bazie), sięgamy po link "enchant:".
    if spellID and D.R[spellID] then
      addRecipeLines(self, spellID)
    else
      local es = recipesFromEnchantID(enchantID)
      if es then
        for i = 1, math.min(#es, 3) do addRecipeLines(self, es[i]) end
      end
    end
  end
end

-- Klient ustala rozmiar tooltipa, zanim uruchomi się nasz hook, a samo AddLine
-- ramki nie powiększa: dopisany tekst wisiał pod tooltipem, bez tła. Ponowne
-- Show() na pokazanym tooltipie przelicza wysokość i szerokość — tak samo robi
-- FrameXML po każdej serii AddLine. Ukrytego tooltipa nie pokazujemy.
local function onTooltip(self, ...)
  if not self or not self.AddLine or not self.NumLines then return end
  local before = self:NumLines()
  addLines(self, ...)
  if self:NumLines() > before and self:IsShown() then self:Show() end
end

-- Dopisuje do własnego tooltipa addona informacje o recepturach związanych
-- z przedmiotem — te same linie, które hook dodaje do tooltipów w grze.
function Tooltip:AddItemInfo(tip, itemID)
  if not tip or not itemID or not tip.AddLine then return end
  local idx = NR.idx
  if not idx then return end
  local sids = idx.itemRecipes[itemID]
  if sids then
    for i = 1, math.min(#sids, 3) do addRecipeLines(tip, sids[i]) end
    return
  end
  local cs = idx.craftRecipes[itemID]
  if cs then
    for i = 1, math.min(#cs, 3) do addCraftedLines(tip, cs[i]) end
  end
end

-- Każdy resolver zamienia argumenty wywołania tooltipa na ID przedmiotu,
-- zaklęcia albo ulepszenia. Używamy funkcji Get*Link z 3.3.5a; każda jest
-- sprawdzana na istnienie, więc brak funkcji w danym kliencie to brak linii,
-- a nie błąd. Nazwy i liczby argumentów zgodne z FrameXML 3.3.5a.
local RESOLVERS = {
  SetBagItem = function(bag, slot)
    if GetContainerItemLink then return idsFromLink(GetContainerItemLink(bag, slot)) end
  end,
  SetMerchantItem = function(i)
    if GetMerchantItemLink then return idsFromLink(GetMerchantItemLink(i)) end
  end,
  SetBuybackItem = function(i)
    if GetBuybackItemLink then return idsFromLink(GetBuybackItemLink(i)) end
  end,
  SetAuctionItem = function(typ, i)
    if GetAuctionItemLink then return idsFromLink(GetAuctionItemLink(typ, i)) end
  end,
  -- Wiersz receptury: SetTradeSkillItem(index). Reagent: SetTradeSkillItem(index,
  -- reagentIndex) — reagent ma własny getter, bo GetTradeSkillItemLink zwraca
  -- link wytwarzanego przedmiotu i dodatkowy argument ignoruje
  -- (Blizzard_TradeSkillUI.xml: SetTradeSkillItem(selectedSkill, reagentID)
  -- oraz GetTradeSkillReagentItemLink(selectedSkill, reagentID)).
  SetTradeSkillItem = function(i, reagent)
    local link
    if reagent ~= nil then
      if not GetTradeSkillReagentItemLink then return end
      link = GetTradeSkillReagentItemLink(i, reagent)
    else
      if not GetTradeSkillItemLink then return end
      link = GetTradeSkillItemLink(i)
    end
    local itemID, spellID, enchantID = idsFromLink(link)
    if not reagent and GetTradeSkillRecipeLink then
      -- sam wiersz receptury w oknie rzemiosła: link receptury bywa linkiem
      -- "enchant:" z ID zaklęcia (zaklinanie nie wytwarza przedmiotu, więc link
      -- przedmiotu bywa pusty)
      local _, rs, re = idsFromLink(GetTradeSkillRecipeLink(i))
      spellID = spellID or rs
      enchantID = enchantID or re
    end
    return itemID, spellID, enchantID
  end,
  SetInventoryItem = function(unit, slot)
    if GetInventoryItemLink then return idsFromLink(GetInventoryItemLink(unit, slot)) end
  end,
  SetQuestItem = function(typ, i)
    if GetQuestItemLink then return idsFromLink(GetQuestItemLink(typ, i)) end
  end,
  SetQuestLogItem = function(typ, i)
    if GetQuestLogItemLink then return idsFromLink(GetQuestLogItemLink(typ, i)) end
  end,
  SetLootItem = function(i)
    if GetLootSlotLink then return idsFromLink(GetLootSlotLink(i)) end
  end,
  SetLootRollItem = function(id)
    if GetLootRollItemLink then return idsFromLink(GetLootRollItemLink(id)) end
  end,
  SetSendMailItem = function(i)
    if GetSendMailItemLink then return idsFromLink(GetSendMailItemLink(i)) end
  end,
  -- Skrzynka: MailFrame.lua woła SetInboxItem(self.index) dla maila z jednym
  -- załącznikiem (indeks załącznika = 1), a MailFrame.xml dla otwartego maila
  -- podaje oba argumenty.
  SetInboxItem = function(mailID, i)
    if not GetInboxItemLink or mailID == nil then return end
    return idsFromLink(GetInboxItemLink(mailID, i or 1))
  end,
  SetTradePlayerItem = function(i)
    if GetTradePlayerItemLink then return idsFromLink(GetTradePlayerItemLink(i)) end
  end,
  SetTradeTargetItem = function(i)
    if GetTradeTargetItemLink then return idsFromLink(GetTradeTargetItemLink(i)) end
  end,
  SetGuildBankItem = function(tab, slot)
    if GetGuildBankItemLink then return idsFromLink(GetGuildBankItemLink(tab, slot)) end
  end,
  SetTrainerService = function(i)
    if GetTrainerServiceItemLink then return idsFromLink(GetTrainerServiceItemLink(i)) end
  end,
  SetHyperlink = function(link)
    return idsFromLink(link)
  end,
  -- SetSpell dostaje INDEKS ze spellbooka (i typ książki), a nie ID zaklęcia,
  -- więc ID odczytujemy z linku zwracanego przez GetSpellLink. Nigdy nie
  -- zgadujemy, że argument jest ID receptury.
  SetSpell = function(index, bookType)
    if not GetSpellLink then return end
    -- GetSpellLink zwraca (spellLink, tradeSkillLink); drugi bywa linkiem
    -- ulepszenia. Czytamy oba, żeby nieznane zaklęcie nie zasłoniło ulepszenia.
    local link, link2 = GetSpellLink(index, bookType)
    local _, s1, e1 = idsFromLink(link)
    local _, s2, e2 = idsFromLink(link2)
    return nil, s1 or s2, e1 or e2
  end,
  SetSpellByID = function(spellID)
    if type(spellID) == "number" then return nil, spellID end
  end,
  -- Nagroda w postaci zaklęcia: tooltip nie dostaje argumentów, więc bierzemy
  -- link zaklęcia nagrody (GetQuestSpellLink / GetQuestLogSpellLink). Sam link
  -- wystarczy — recepturę rozpoznajemy po ID w bazie.
  SetQuestRewardSpell = function()
    if GetQuestSpellLink then return nil, linkID(GetQuestSpellLink(), "spell") end
  end,
  SetQuestLogRewardSpell = function()
    if GetQuestLogSpellLink then return nil, linkID(GetQuestLogSpellLink(), "spell") end
  end,
}

-- ---------------------------------------------------------------------------
-- tło tooltipów gry
-- ---------------------------------------------------------------------------
-- Na części klientów tooltip gry nie ma tła (szablon bez <Backdrop>, kolor z
-- alpha 0 albo podmieniona tekstura): tekst jest, ale nie ma go na czym czytać.
-- Nie ruszamy tooltipa klienta. Dodajemy POD nim własną ramkę z jednolitym
-- kolorem, w warstwie niższej niż tooltip i zakotwiczoną do jego narożników:
--   * na zdrowym kliencie jest schowana za jego tłem (nic się nie zmienia),
--   * przy braku tła widać ją i cały tekst daje się przeczytać.
-- Tryby (/nr tipbg): auto (domyślnie) - tylko gdy klient nie ma widocznego tła,
-- on - zawsze, off - nigdy. Tryb "on" jest zaworem na przypadek, którego nie
-- da się wykryć: GetBackdrop zwraca poprawne tło, ale plik tekstury jest
-- przezroczysty.

local TIPBG = { 0.05, 0.05, 0.09, 0.95 }
local TIPBG_BORDER = { 0.45, 0.45, 0.58, 1 }
local TIPBG_INSET = 2
local TIPBG_MIN_ALPHA = 0.05
-- Kolejność warstw ramek w 3.3.5a (od najniższej przypisywalnej; `WORLD` jest
-- zarezerwowane i klient go nie przypisze). Podkład musi być w warstwie niższej
-- niż tooltip, żeby nigdy nie zasłaniać jego tekstu ani tła klienta.
local STRATA = {
  "BACKGROUND", "LOW", "MEDIUM", "HIGH",
  "DIALOG", "FULLSCREEN", "FULLSCREEN_DIALOG", "TOOLTIP",
}

local function strataIndex(name)
  for i = 1, #STRATA do
    if STRATA[i] == name then return i end
  end
end

-- Warstwa niższa niż warstwa tooltipa; nil, gdy nie da się jej ustalić albo
-- tooltip jest już w najniższej przypisywalnej warstwie.
local function strataBelow(tt)
  if type(tt.GetFrameStrata) ~= "function" then return nil end
  local ok, name = pcall(tt.GetFrameStrata, tt)
  if not ok then return nil end
  local i = strataIndex(name)
  if not i or i < 2 then return nil end
  return STRATA[i - 1]
end

-- Czy ramka naprawdę leży w warstwie niższej niż tooltip. Sprawdzamy to po
-- każdej próbie ustawienia warstwy: klient może odmówić, a podkład pokazany
-- nad tooltipem zasłaniałby jego tekst.
local function isBelow(frame, tt)
  if type(frame.GetFrameStrata) ~= "function" or type(tt.GetFrameStrata) ~= "function" then
    return false
  end
  local okF, fs = pcall(frame.GetFrameStrata, frame)
  local okT, ts = pcall(tt.GetFrameStrata, tt)
  if not okF or not okT then return false end
  local fi, ti = strataIndex(fs), strataIndex(ts)
  return fi ~= nil and ti ~= nil and fi < ti
end

-- Czy tooltip klienta ma własne, widoczne tło. Gdy nie da się tego ustalić
-- (klient bez GetBackdrop), zwracamy true: bez wiedzy nic nie dodajemy.
local function hasVisibleBackdrop(tt)
  if type(tt.GetBackdrop) ~= "function" then return true end
  local ok, bd = pcall(tt.GetBackdrop, tt)
  if not ok then return true end
  if type(bd) ~= "table" then return false end
  if type(bd.bgFile) ~= "string" or bd.bgFile == "" then return false end
  if type(tt.GetBackdropColor) == "function" then
    local okC, cr, cg, cb, ca = pcall(tt.GetBackdropColor, tt)
    if okC and type(ca) == "number" and ca < TIPBG_MIN_ALPHA then return false end
  end
  return true
end

local function makeUnderlay(tt, strata)
  if not (CreateFrame and UIParent) then return nil end
  local ttName = (type(tt.GetName) == "function" and tt:GetName()) or "GameTooltip"
  local ok, f = pcall(function()
    local f = CreateFrame("Frame", "NavigatorRecBg" .. ttName, UIParent)
    -- klient może odmówić ustawienia warstwy; ramka ma być wtedy zbudowana
    -- w całości i ukryta, a o pokazaniu decyduje isBelow w EnsureBackdrop
    pcall(f.SetFrameStrata, f, strata)
    f:Hide()
    -- tło: jednolity kolor, bez żadnego pliku tekstury (nie zależy od MPQ)
    local bg = f:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetTexture(TIPBG[1], TIPBG[2], TIPBG[3], TIPBG[4])
    f.nrBackground = bg
    local function edge(p1, p2, horizontal)
      local t = f:CreateTexture(nil, "BORDER")
      t:SetTexture(TIPBG_BORDER[1], TIPBG_BORDER[2], TIPBG_BORDER[3], TIPBG_BORDER[4])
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
    -- kotwice do narożników tooltipa: podkład zawsze ma jego rozmiar, także
    -- gdy klient zmienia rozmiar tooltipa po pokazaniu
    f:SetPoint("TOPLEFT", tt, "TOPLEFT", TIPBG_INSET, -TIPBG_INSET)
    f:SetPoint("BOTTOMRIGHT", tt, "BOTTOMRIGHT", -TIPBG_INSET, TIPBG_INSET)
    return f
  end)
  if not ok or type(f) ~= "table" then return nil end
  return f
end

local function hideUnderlay(tt)
  local under = tt.__nrUnderlay
  if under and under.Hide then pcall(under.Hide, under) end
end

function Tooltip:BackdropMode()
  local mode = NR.db and NR.db.tipBg
  if mode ~= "on" and mode ~= "off" then mode = "auto" end
  return mode
end

-- Pokazuje albo ukrywa podkład pod tooltipem klienta. Wołane przy każdym
-- pokazaniu tooltipa (OnShow), więc reaguje na zmianę trybu i tła klienta.
function Tooltip:EnsureBackdrop(tt)
  if type(tt) ~= "table" then return end
  -- tooltip ukryty (np. przez hook innego addona): podkład jest osobną ramką
  -- pod UIParent, więc nie zniknąłby razem z nim
  if type(tt.IsShown) == "function" then
    local ok, shown = pcall(tt.IsShown, tt)
    if ok and not shown then hideUnderlay(tt) return end
  end
  local mode = self:BackdropMode()
  local want
  if mode == "on" then want = true
  elseif mode == "off" then want = false
  else want = not hasVisibleBackdrop(tt) end

  local strata = want and strataBelow(tt) or nil
  if not strata then hideUnderlay(tt) return end

  local under = tt.__nrUnderlay
  if not under then
    under = makeUnderlay(tt, strata)
    if not under then return end
    tt.__nrUnderlay = under
  else
    -- tooltip mógł od ostatniego razu zmienić warstwę
    pcall(under.SetFrameStrata, under, strata)
  end
  -- klient może odmówić ustawienia warstwy (błąd albo ciche zignorowanie):
  -- podkład nad tooltipem zasłaniałby jego tekst, więc go nie pokazujemy
  if not isBelow(under, tt) then hideUnderlay(tt) return end
  if under.Show then pcall(under.Show, under) end
end

-- Po zmianie trybu (/nr tipbg) od razu przełącza podkłady pokazanych tooltipów.
function Tooltip:RefreshBackdrops()
  for _, tt in ipairs(self.frames or {}) do
    if type(tt.IsShown) == "function" and tt:IsShown() then
      pcall(self.EnsureBackdrop, self, tt)
    end
  end
end

local function fmtNum(v)
  if type(v) ~= "number" then return "?" end
  return format("%.2f", v)
end

local GEOM_TEXT_MAX = 40

-- Prostokąt obiektu w układzie ekranu (góra/dół/lewo/prawo). nil, gdy obiekt nie
-- ma tych metod albo wywołanie się nie powiedzie: diagnostyka nie może wyłożyć
-- komendy.
local function geomRect(obj)
  if type(obj) ~= "table" then return nil end
  if type(obj.GetTop) ~= "function" or type(obj.GetBottom) ~= "function"
    or type(obj.GetLeft) ~= "function" or type(obj.GetRight) ~= "function" then
    return nil
  end
  local ok, top, bottom, left, right = pcall(function()
    return obj:GetTop(), obj:GetBottom(), obj:GetLeft(), obj:GetRight()
  end)
  if not ok then return nil end
  return { top = top, bottom = bottom, left = left, right = right }
end

-- Najniższa widoczna linia tekstu w tooltipie: pokazany region FontString o
-- najmniejszym GetBottom (najniżej na ekranie). Zwraca { rect, name, text } albo
-- nil, gdy nie da się jej ustalić. Ukryte regiony (nieużyte linie szablonu) i
-- nie-napisy (tekstury tła, ikony) pomijamy.
local function lowestTextLine(tt)
  if type(tt.GetRegions) ~= "function" then return nil end
  local ok, regions = pcall(function()
    return { tt:GetRegions() }
  end)
  if not ok or type(regions) ~= "table" then return nil end
  local best
  for i = 1, #regions do
    local r = regions[i]
    if type(r) == "table" and type(r.GetObjectType) == "function"
      and type(r.IsShown) == "function" then
      local okT, kind = pcall(r.GetObjectType, r)
      local okS, shown = pcall(r.IsShown, r)
      if okT and kind == "FontString" and okS and shown then
        local rect = geomRect(r)
        if rect and type(rect.bottom) == "number" then
          if not best or rect.bottom < best.rect.bottom then
            best = { rect = rect, region = r }
          end
        end
      end
    end
  end
  if not best then return nil end
  local name, text
  if type(best.region.GetName) == "function" then
    local okN, n = pcall(best.region.GetName, best.region)
    if okN and type(n) == "string" then name = n end
  end
  if type(best.region.GetText) == "function" then
    local okX, t = pcall(best.region.GetText, best.region)
    if okX and type(t) == "string" then text = t end
  end
  return { rect = best.rect, name = name, text = text }
end

-- Tekst linii do raportu: jak wszystko, co trafia na ekran, bez polskich znaków
-- (NR:Plain), bez znaków nowej linii, ucięty do GEOM_TEXT_MAX bajtów, ale bez
-- rozcinania znaku UTF-8 (kolejny bajt nie może być bajtem kontynuacji).
local function shortText(t)
  if type(t) ~= "string" then return "?" end
  local s = (NR:Plain(t):gsub("[\r\n]", " "))
  if #s <= GEOM_TEXT_MAX then return s end
  local cut = GEOM_TEXT_MAX
  while cut > 0 and cut < #s do
    local b = string.byte(s, cut + 1)
    if not b or b < 128 or b >= 192 then break end
    cut = cut - 1
  end
  return sub(s, 1, cut) .. "..."
end

-- Wypisuje, co addon widzi o tle tooltipów klienta (diagnostyka /nr tipbg).
function Tooltip:PrintBackdropState()
  local mode = self:BackdropMode()
  NR:Printf(NR:T("msg_tipbg_mode"), mode)
  local allVisible = true
  local anyShown = false
  for _, tt in ipairs(self.frames or {}) do
    local name = (type(tt.GetName) == "function" and tt:GetName()) or "?"
    local bdText, bgFile, color, visible = NR:T("msg_tipbg_unknown"), "-", "?", false
    if type(tt.GetBackdrop) == "function" then
      local ok, bd = pcall(tt.GetBackdrop, tt)
      if ok then
        if type(bd) == "table" and type(bd.bgFile) == "string" and bd.bgFile ~= "" then
          bdText, bgFile, visible = NR:T("msg_tipbg_yes"), bd.bgFile, true
        else
          bdText = NR:T("msg_tipbg_no")
        end
      end
    end
    if not visible then allVisible = false end
    if type(tt.GetBackdropColor) == "function" then
      local ok, cr, cg, cb, ca = pcall(tt.GetBackdropColor, tt)
      if ok then
        color = fmtNum(cr) .. "," .. fmtNum(cg) .. "," .. fmtNum(cb) .. "," .. fmtNum(ca)
      end
    end
    local strata = "?"
    if type(tt.GetFrameStrata) == "function" then
      local ok, s = pcall(tt.GetFrameStrata, tt)
      if ok and type(s) == "string" then strata = s end
    end
    local under = tt.__nrUnderlay
    local underOn = under ~= nil and type(under.IsShown) == "function" and under:IsShown()
    NR:Printf(NR:T("msg_tipbg_state"), name, bdText, bgFile, color, strata,
      NR:T(underOn and "msg_tipbg_under_on" or "msg_tipbg_under_off"))

    -- Geometria: mierzymy tylko pokazany tooltip (na ukrytym prostokąty są
    -- nieaktualne). Chodzi o to, czy ramka klienta obejmuje dopisane linie.
    local shown = false
    if type(tt.IsShown) == "function" then
      local okS, v = pcall(tt.IsShown, tt)
      if okS and v then shown = true end
    end
    if shown then
      anyShown = true
      local lines = "?"
      if type(tt.NumLines) == "function" then
        local okL, n = pcall(tt.NumLines, tt)
        if okL and type(n) == "number" then lines = tostring(n) end
      end
      local fr = geomRect(tt)
      NR:Printf(NR:T("msg_tipbg_geom_frame"), name, lines,
        fmtNum(fr and fr.top), fmtNum(fr and fr.bottom), fmtNum(fr and fr.left),
        fmtNum(fr and fr.right))
      local line = lowestTextLine(tt)
      if not line then
        NR:Printf(NR:T("msg_tipbg_geom_unknown"), name)
      else
        NR:Printf(NR:T("msg_tipbg_geom_line"), line.name or "?",
          fmtNum(line.rect.bottom), fmtNum(line.rect.left), fmtNum(line.rect.right),
          shortText(line.text))
        if fr and type(fr.bottom) == "number" and type(line.rect.bottom) == "number" then
          local diff = fr.bottom - line.rect.bottom
          if diff > 0.5 then
            NR:Printf(NR:T("msg_tipbg_geom_below_yes"), fmtNum(diff))
          else
            NR:Printf(NR:T("msg_tipbg_geom_below_no"))
          end
        end
      end
      if under then
        local ur = geomRect(under)
        local us = "?"
        if type(under.GetFrameStrata) == "function" then
          local okU, s = pcall(under.GetFrameStrata, under)
          if okU and type(s) == "string" then us = s end
        end
        NR:Printf(NR:T("msg_tipbg_geom_under"),
          NR:T(underOn and "msg_tipbg_under_on" or "msg_tipbg_under_off"),
          fmtNum(ur and ur.top), fmtNum(ur and ur.bottom), fmtNum(ur and ur.left),
          fmtNum(ur and ur.right), us)
      else
        NR:Printf(NR:T("msg_tipbg_geom_under_none"))
      end
    end
  end
  -- Wskazówka na przypadek, którego nie da się wykryć: klient raportuje tło,
  -- ale jego tekstura jest przezroczysta. Wtedy pomaga tylko tryb "on".
  if mode == "off" then
    NR:Printf(NR:T("msg_tipbg_hint_off"))
  elseif mode == "auto" and allVisible then
    NR:Printf(NR:T("msg_tipbg_hint_auto"))
  end
  if not anyShown then
    NR:Printf(NR:T("msg_tipbg_geom_hint"))
  end
end

function Tooltip:Init()
  if self.inited then return end
  self.inited = true

  local frames = {}
  if GameTooltip then tinsert(frames, GameTooltip) end
  if ItemRefTooltip then tinsert(frames, ItemRefTooltip) end
  self.frames = frames

  for _, tt in ipairs(frames) do
    -- Tło: OnShow/OnHide łapią każde pokazanie i ukrycie tooltipa, także
    -- wywołane z wnętrza klienta (np. przez SetHyperlink).
    if type(tt.HookScript) == "function" then
      pcall(tt.HookScript, tt, "OnShow", function(self)
        pcall(Tooltip.EnsureBackdrop, Tooltip, self)
      end)
      pcall(tt.HookScript, tt, "OnHide", function(self) hideUnderlay(self) end)
    end
    for name, resolver in pairs(RESOLVERS) do
      NR:HookMethod(tt, name, function(self, ...)
        local ok, itemID, spellID, enchantID = pcall(resolver, ...)
        if ok then
          pcall(onTooltip, self, itemID, spellID, enchantID)
        end
      end)
    end
  end

  -- Alt + klik na przedmiocie, zaklęciu albo ulepszeniu otwiera powiązaną
  -- recepturę w oknie addona.
  NR:HookGlobal("HandleModifiedItemClick", function(link)
    if type(link) ~= "string" then return end
    if not (IsAltKeyDown and IsAltKeyDown()) then return end
    if not NR.idx or not NR.GUI then return end
    local sid
    local itemID, spellID, enchantID = idsFromLink(link)
    if itemID then
      local sids = NR.idx.itemRecipes[itemID] or NR.idx.craftRecipes[itemID]
      if sids then sid = sids[1] end
    elseif spellID then
      if D.R[spellID] then sid = spellID end
    elseif enchantID then
      local es = recipesFromEnchantID(enchantID)
      if es then sid = es[1] end
    end
    if sid then NR.GUI:ShowRecipe(sid) end
  end)
end
