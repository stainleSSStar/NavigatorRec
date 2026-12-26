-- Atrapa API WoW 3.3.5a. Odwzorowuje zachowania, na których addon się potykał:
--   * tooltip zmienia rozmiar dopiero przy Show(), nie przy AddLine(),
--   * Hide() zabiera tooltipowi właściciela i linie, a bez właściciela jest pusty,
--   * zwinięte grupy i filtry ukrywają wiersze przed API okna rzemiosła i umiejętności.
NOW, CHAT, FRAMES = 0, {}, {}
ITEMS, SKILLS, TRADE, BOOK = {}, {}, nil, {}
local LINE = 14
local M = {}
local meta = { __index = function(_, k)
  if M[k] then return M[k] end
  -- pozostałe metody ramek nie mają tu znaczenia; pola addona zostają nil
  if type(k) == "string" and k:match("^%u") then return function() end end
end }

function CreateFrame(kind, name, parent)
  local f = setmetatable({ kind = kind, name = name, parent = parent, scripts = {}, events = {}, shown = true, h = 0, lines = 0 }, meta)
  FRAMES[#FRAMES + 1] = f
  if name then _G[name] = f end
  if kind == "GameTooltip" then f.shown = false end
  if name == "NavigatorRecSearchBox" then f.text = "" end
  return f
end
function M:CreateTexture() return CreateFrame("Texture", nil, self) end
function M:CreateFontString() return CreateFrame("FontString", nil, self) end
function M:GetName() return self.name end
function M:SetScript(n, f) self.scripts[n] = f end
function M:GetScript(n) return self.scripts[n] end
function M:HookScript(n, f)
  local old = self.scripts[n]
  self.scripts[n] = function(...) if old then old(...) end f(...) end
end
function M:RegisterEvent(e) self.events[e] = true end
function M:IsShown() return self.shown and 1 or nil end
function M:Show()
  local was = self.shown
  self.shown = true
  if self.kind == "GameTooltip" then self.h = self.lines * LINE end
  if not was and self.scripts.OnShow then self.scripts.OnShow(self) end
end
function M:Hide()
  local was = self.shown
  self.shown = false
  if self.kind == "GameTooltip" then self.owner = nil self:ClearLines() end
  if was and self.scripts.OnHide then self.scripts.OnHide(self) end
end
function M:SetPoint(...) self.point = { ... } end
function M:SetWidth(w) self.w = w end
function M:SetScale(s) self.scale = s end
function M:SetText(t) self.text = t end
function M:GetText() return self.text end
function M:GetTextColor() return 1, 1, 1 end
function M:GetStringWidth() return #(self.text or "") * 6 end
function M:GetFrameLevel() return 1 end
function M:GetFrameStrata() return "TOOLTIP" end
function M:GetWidth() return self.name == "WorldMapButton" and 1000 or self.w or 100 end
function M:GetHeight() return self.name == "WorldMapButton" and 500 or self.h end
function M:GetCenter() return 0, 0 end
function M:GetLeft() return 0 end
function M:GetTop() return 0 end
function M:GetEffectiveScale() return 1 end
function M:GetValue() return 0 end
function M:GetChecked() return self.checked end
function M:GetBackdrop() return { bgFile = "Interface\\Tooltips\\UI-Tooltip-Background" } end
function M:GetBackdropColor() return 0.1, 0.1, 0.2, 1 end

-- tooltipy
function M:SetOwner(o) self:ClearLines() self.owner = o end
function M:NumLines() return self.lines end
function M:ClearLines()
  for i = 1, self.lines do
    _G[self.name .. "TextLeft" .. i].text = nil
    _G[self.name .. "TextRight" .. i].shown = false -- tekst zostaje, jak w kliencie
  end
  self.lines = 0
end
function M:AddLine(t, _, _, _, right)
  self.lines = self.lines + 1
  local l, r = self.name .. "TextLeft" .. self.lines, self.name .. "TextRight" .. self.lines
  if not rawget(_G, l) then CreateFrame("FontString", l) CreateFrame("FontString", r) _G[r].shown = false end
  _G[l].text = t
  if type(right) == "string" then _G[r].text, _G[r].shown = right, true end
end
function M:SetHyperlink(link)
  if not self.owner then return end
  self:ClearLines()
  local it = ITEMS[tonumber(link:match("item:(%d+)") or 0)]
  if it and it.cached == false then self:AddLine("Retrieving item information")
  elseif it then
    self:AddLine(it.name)
    for _, t in ipairs(it) do
      if type(t) == "table" then self:AddLine(t[1], 1, 1, 1, t[2]) else self:AddLine(t) end
    end
  else self:AddLine("spell") end
  self:Show()
end
function M:SetBagItem(_, slot) self:SetHyperlink("item:" .. slot) end
function GetContainerItemLink(_, slot) return "|cffffffff|Hitem:" .. slot .. ":0:0|h[x]|h|r" end

UIParent = CreateFrame("Frame", "UIParent")
Minimap = CreateFrame("Frame", "Minimap", UIParent)
GameTooltip = CreateFrame("GameTooltip", "GameTooltip", UIParent)
ItemRefTooltip = CreateFrame("GameTooltip", "ItemRefTooltip", UIParent)
WorldMapFrame = CreateFrame("Frame", "WorldMapFrame", UIParent) WorldMapFrame.shown = false
WorldMapDetailFrame = CreateFrame("Frame", "WorldMapDetailFrame", WorldMapFrame)
WorldMapButton = CreateFrame("Frame", "WorldMapButton", WorldMapFrame)
SpellBookFrame = CreateFrame("Frame", "SpellBookFrame", UIParent)
DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) CHAT[#CHAT + 1] = m end }
SlashCmdList, UISpecialFrames = {}, {}
BOOKTYPE_SPELL = "spell"
ITEM_SPELL_KNOWN = "Already known"
ERR_SKILL_UP_SI = "Your skill in %s has increased to %d."
SIDE, LEVELOFPLAYER = "Alliance", 20
RACE, CLASS = "Human", "WARRIOR"
function UnitRace() return RACE, RACE end
function UnitClass() return CLASS, CLASS end
MOUNTS, REPS = {}, {}   -- zaklęcia wierzchowców; { frakcja, nastawienie }
function GetNumCompanions() return #MOUNTS end
function GetCompanionInfo(_, i) return i, "Mount", MOUNTS[i] end
function GetNumFactions() return #REPS end
function GetFactionInfo(i) return REPS[i][1], "", REPS[i][2] end
function UnitFactionGroup() return SIDE end
function UnitLevel() return LEVELOFPLAYER end
ERR_LEARN_RECIPE_S = "You have learned how to create a new item: %s."

function hooksecurefunc(a, b, c)
  if type(a) == "string" then a, b, c = _G, a, b end
  local old = a[b]
  a[b] = function(...) local r = { old(...) } c(...) return unpack(r) end
end
function GetTime() return NOW end
function GetLocale() return "enUS" end
function UnitName() return "Tester" end
function GetRealmName() return "Icecrown" end
-- mapa: MAPID = oglądana, PLAYERMAP = strefa gracza (ID z WorldMapArea)
MAPID, PLAYERMAP, ZONE, LEVEL = 4, 4, "Durotar", 0
function GetZoneText() return ZONE end
function GetCurrentMapAreaID() return MAPID + 1 end
function SetMapToCurrentZone() MAPID = PLAYERMAP end
function SetMapByID(id) MAPID = id end
function GetCurrentMapDungeonLevel() return LEVEL end
function SetDungeonMapLevel(l) LEVEL = l end
function DungeonUsesTerrainMap() return TERRAIN end
function GetPlayerMapPosition() return 0, 0 end
function IsAltKeyDown() end
function HandleModifiedItemClick() end
function FauxScrollFrame_GetOffset() return 0 end
function FauxScrollFrame_SetOffset() end
function FauxScrollFrame_Update() end
function FauxScrollFrame_OnVerticalScroll() end
function strtrim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
SPELLS = {}
function GetSpellInfo(id) return SPELLS[id] end
function GetItemInfo(id) local it = ITEMS[id] if it and it.cached ~= false then return it.name, nil, 1, 1, 1 end end
function IsSpellKnown() return false end
function GetNumSpellTabs() return 1 end
function GetSpellTabInfo() return "General", "", 0, #BOOK end
function GetSpellName(i) return BOOK[i] end
-- drugi wynik: link profesji; LINKS[nazwa] = "<zaklęcie>:<poziom>:<maks>:<GUID>:<bitmapa>"
LINKS = {}
local function tradeLink(name)
  return LINKS[name] and "|cffffd000|Htrade:" .. LINKS[name] .. "|h[" .. name .. "]|h|r" or nil
end
function GetSpellLink(i)
  return "|cff71d5ff|Hspell:" .. (900000 + i) .. "|h[" .. BOOK[i] .. "]|h|r", tradeLink(BOOK[i])
end
function GetTradeSkillListLink() return TRADE and tradeLink(TRADE.name) end

local function fire(e, ...)
  for _, f in ipairs(FRAMES) do if f.events[e] and f.scripts.OnEvent then f.scripts.OnEvent(f, e, ...) end end
end
FIRE = fire
function TICK(dt)
  for _ = 1, 20 do
    NOW = NOW + dt / 20
    for _, f in ipairs(FRAMES) do
      if f.shown and f.scripts.OnUpdate and f.kind == "Frame" and not f.name then f.scripts.OnUpdate(f, dt / 20) end
    end
  end
end

-- lista umiejętności: { header, { nazwa, rank, tymczasowe, max }, ... }
SKILLCHANGES = 0
local function skillRows()
  local out = {}
  for _, g in ipairs(SKILLS) do
    out[#out + 1] = g
    if g.open then for _, s in ipairs(g) do out[#out + 1] = s end end
  end
  return out
end
function GetNumSkillLines() return #skillRows() end
function GetSkillLineInfo(i)
  local r = skillRows()[i]
  if r.header then return r.header, 1, r.open and 1 or nil, 0, 0, 0, 0 end
  return r[1], nil, nil, r[2], 0, r[4] or 0, r[3]
end
local function skillToggle(open)
  return function(i) skillRows()[i].open = open SKILLCHANGES = SKILLCHANGES + 1 fire("SKILL_LINES_CHANGED") end
end
ExpandSkillHeader, CollapseSkillHeader = skillToggle(true), skillToggle(false)

-- okno rzemiosła
TradeSkillFrameAvailableFilterCheckButton = CreateFrame("CheckButton", "TradeSkillFrameAvailableFilterCheckButton")
local function tradeRows()
  local out = {}
  if not TRADE then return out end
  for gi, g in ipairs(TRADE) do
    if TRADE.sub == 0 or TRADE.sub == gi then
      local rows = {}
      for _, r in ipairs(g) do
        if (not TRADE.makeable or r.can) and r[2]:lower():find(TRADE.text:lower(), 1, true) then rows[#rows + 1] = r end
      end
      if #rows > 0 then
        out[#out + 1] = g
        if g.open then for _, r in ipairs(rows) do out[#out + 1] = r end end
      end
    end
  end
  return out
end
local function changed() TRADE.changes = (TRADE.changes or 0) + 1 fire("TRADE_SKILL_UPDATE") end
function IsTradeSkillLinked() return TRADE and TRADE.linked end
function GetTradeSkillLine() if TRADE then return TRADE.name, 450, 450 end return "UNKNOWN", 0, 0 end
function GetNumTradeSkills() return #tradeRows() end
function GetTradeSkillInfo(i)
  local r = tradeRows()[i]
  if not r then return end
  if r.header then return r.header, "header", 0, r.open and 1 or nil end
  return r[2], "optimal", 0
end
function GetTradeSkillRecipeLink(i)
  local r = tradeRows()[i]
  if r and not r.header then return "|cffffd000|Henchant:" .. r[1] .. "|h[" .. r[2] .. "]|h|r" end
end
function GetTradeSkillItemLink() end
function ExpandTradeSkillSubClass(i) tradeRows()[i].open = true changed() end
function CollapseTradeSkillSubClass(i) tradeRows()[i].open = false changed() end
function TradeSkillOnlyShowMakeable(v) TRADE.makeable = v and true or false changed() end
function GetTradeSkillItemNameFilter() return TRADE.text ~= "" and TRADE.text or nil end
function SetTradeSkillItemNameFilter(t) TRADE.text = t or "" changed() end
function GetTradeSkillItemLevelFilter() return 0, 0 end
function SetTradeSkillItemLevelFilter() changed() end
function GetTradeSkillSubClasses() local n = {} for i, g in ipairs(TRADE) do n[i] = g.header end return unpack(n) end
function GetTradeSkillSubClassFilter(i) return (TRADE.sub == i) and 1 or nil end
function SetTradeSkillSubClassFilter(i) TRADE.sub = i changed() end
function GetTradeSkillInvSlots() return "Head" end
function GetTradeSkillInvSlotFilter(i) return i == 0 and 1 or nil end
function SetTradeSkillInvSlotFilter() changed() end
