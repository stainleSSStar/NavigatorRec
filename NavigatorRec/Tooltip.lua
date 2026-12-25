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

local function onTooltip(self, itemID, spellID, enchantID)
  if not self or not self.AddLine then return end
  local idx = NR.idx
  if not idx then return end
  if itemID then
    local sids = idx.itemRecipes[itemID]
    if sids then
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

function Tooltip:Init()
  if self.inited then return end
  self.inited = true

  local frames = {}
  if GameTooltip then tinsert(frames, GameTooltip) end
  if ItemRefTooltip then tinsert(frames, ItemRefTooltip) end

  for _, tt in ipairs(frames) do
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
