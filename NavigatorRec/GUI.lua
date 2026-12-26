-- NavigatorRec — okno główne: kategorie (profesje), lista receptur, szczegóły i źródła.
local addonName, ns = ...
local NR = ns
local D = NR.Data

local GUI = {}
NR.GUI = GUI

local tinsert, sort, format = table.insert, table.sort, string.format
local max, min = math.max, math.min

local ROW_H = 22
local NROWS = 20
local NSRC = 16
local WIN_W, WIN_H = 1000, 620
local LEFT_X, LEFT_W = 14, 180
local MID_X, MID_W = 202, 340
local RIGHT_X, RIGHT_W = 572, 400
local LIST_Y = -114
local SRC_Y = -196
-- pierwszy wiersz kategorii: pod przełącznikiem widoku
local PROF_Y = -120
-- miejsce na tekst w wierszach (ikona z lewej, znacznik „znana" i poziom z prawej)
local ROW_NAME_W = MID_W - 24 - 26 - 50
local SRC_TEXT_W = RIGHT_W - 24 - 26 - 6
local DETAIL_NAME_W = RIGHT_W - 48 - 6
local ITEM_TEXT_W = RIGHT_W - 10 - 24 - 6
local WHEEL_ROWS = 3
local DEFAULT_ICON = NR.DEFAULT_ICON
local ALL_ICON = "Interface\\Icons\\INV_Misc_Map_01"
local KNOWN_ICON = "Interface\\RAIDFRAME\\ReadyCheck-Ready"
-- zakładki, których treść pochodzi z osobnego modułu
local PANELS = { gather = NR.Gather, train = NR.Train }

-- ---------------------------------------------------------------------------
-- drobne widżety
-- ---------------------------------------------------------------------------

-- Strzałki paska przewijania: szablon Blizzarda przewija o pół wysokości paska
-- (UIPanelTemplates.xml:182-199), czyli o 9-10 wierszy naraz. Podmieniamy na ten
-- sam krok, co kółko myszy, żeby zachowanie było spójne.
local function StepBar(bar, dir)
  return function()
    if not bar or not bar.GetValue or not bar.SetValue then return end
    bar:SetValue((bar:GetValue() or 0) + dir * ROW_H * WHEEL_ROWS)
    if PlaySound then PlaySound("UChatScrollButton") end
  end
end

local function OverrideBarButtons(bar)
  if not bar or not bar.GetName then return end
  local name = bar:GetName()
  if not name then return end
  local up = _G[name .. "ScrollUpButton"]
  local down = _G[name .. "ScrollDownButton"]
  if up then up:SetScript("OnClick", StepBar(bar, -1)) end
  if down then down:SetScript("OnClick", StepBar(bar, 1)) end
end

local function MakeTextButton(parent, w, h, font)
  local b = CreateFrame("Button", nil, parent)
  b:SetWidth(w)
  b:SetHeight(h)
  b.bg = b:CreateTexture(nil, "BACKGROUND")
  b.bg:SetAllPoints()
  b.bg:SetTexture(0.16, 0.16, 0.2, 0.92)
  b.hl = b:CreateTexture(nil, "HIGHLIGHT")
  b.hl:SetAllPoints()
  b.hl:SetTexture(1, 1, 1, 0.14)
  b.label = b:CreateFontString(nil, "OVERLAY", font or "GameFontNormalSmall")
  b.label:SetPoint("CENTER", 0, 0)
  return b
end

local function SetButtonActive(b, active)
  if active then
    b.bg:SetTexture(0.25, 0.38, 0.6, 0.95)
  else
    b.bg:SetTexture(0.16, 0.16, 0.2, 0.92)
  end
end

local function MakeCategoryRow(f, i)
  local b = CreateFrame("Button", nil, f)
  b:SetWidth(LEFT_W)
  b:SetHeight(24)
  b:SetPoint("TOPLEFT", LEFT_X, PROF_Y - (i - 1) * 24)
  b.sel = b:CreateTexture(nil, "BACKGROUND")
  b.sel:SetAllPoints()
  b.sel:SetTexture(0.22, 0.32, 0.5, 0.9)
  b.sel:Hide()
  b.hl = b:CreateTexture(nil, "HIGHLIGHT")
  b.hl:SetAllPoints()
  b.hl:SetTexture(1, 1, 1, 0.1)
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetWidth(20)
  b.icon:SetHeight(20)
  b.icon:SetPoint("LEFT", 4, 0)
  b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  b.name = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  b.name:SetPoint("LEFT", 28, 0)
  b.name:SetJustifyH("LEFT")
  b.count = b:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  b.count:SetPoint("RIGHT", -6, 0)
  return b
end

local function MakeRecipeRow(parent, width)
  local r = CreateFrame("Button", nil, parent)
  r:SetWidth(width)
  r:SetHeight(ROW_H)
  r.sel = r:CreateTexture(nil, "BACKGROUND")
  r.sel:SetAllPoints()
  r.sel:SetTexture(0.22, 0.32, 0.5, 0.9)
  r.sel:Hide()
  r.hl = r:CreateTexture(nil, "HIGHLIGHT")
  r.hl:SetAllPoints()
  r.hl:SetTexture(1, 1, 1, 0.1)
  r.icon = r:CreateTexture(nil, "ARTWORK")
  r.icon:SetWidth(18)
  r.icon:SetHeight(18)
  r.icon:SetPoint("LEFT", 3, 0)
  r.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  r.name = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  r.name:SetPoint("LEFT", 26, 0)
  r.name:SetJustifyH("LEFT")
  r.known = r:CreateTexture(nil, "ARTWORK")
  r.known:SetWidth(16)
  r.known:SetHeight(16)
  r.known:SetPoint("RIGHT", -28, 0)
  r.known:SetTexture(KNOWN_ICON)
  r.known:Hide()
  r.skill = r:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  r.skill:SetPoint("RIGHT", -4, 0)
  r.skill:SetJustifyH("RIGHT")
  return r
end

local function MakeSourceRow(parent, width)
  local r = CreateFrame("Button", nil, parent)
  r:SetWidth(width)
  r:SetHeight(ROW_H)
  r.sel = r:CreateTexture(nil, "BACKGROUND")
  r.sel:SetAllPoints()
  r.sel:SetTexture(0.22, 0.32, 0.5, 0.9)
  r.sel:Hide()
  r.hl = r:CreateTexture(nil, "HIGHLIGHT")
  r.hl:SetAllPoints()
  r.hl:SetTexture(1, 1, 1, 0.1)
  r.icon = r:CreateTexture(nil, "ARTWORK")
  r.icon:SetWidth(18)
  r.icon:SetHeight(18)
  r.icon:SetPoint("LEFT", 3, 0)
  r.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  r.text = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  r.text:SetPoint("LEFT", 26, 0)
  r.text:SetJustifyH("LEFT")
  return r
end

local function MakeItemButton(parent)
  local b = CreateFrame("Button", nil, parent)
  b:SetHeight(22)
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetWidth(20)
  b.icon:SetHeight(20)
  b.icon:SetPoint("LEFT", 0, 0)
  b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  b.text:SetPoint("LEFT", 24, 0)
  b.text:SetJustifyH("LEFT")
  b:SetScript("OnEnter", function(self)
    if not self.itemID then return end
    local tip = NR:GetTip()
    if not tip then return end
    tip:SetOwner(self, "ANCHOR_RIGHT")
    -- własny tooltip: prawdziwa treść przedmiotu z klienta albo nazwa z bazy,
    -- z gwarantowanym tłem i czytelnym tekstem
    NR:FillItemTip(tip, self.itemID, self.link)
    if NR.Tooltip and NR.Tooltip.AddItemInfo then
      NR.Tooltip:AddItemInfo(tip, self.itemID)
    end
    tip:Show()
  end)
  b:SetScript("OnLeave", function()
    local tip = NR:GetTip()
    if tip then tip:Hide() end
  end)
  b:SetScript("OnClick", function(self)
    -- wstawia link do aktywnego pola czatu (tak jak Alt+klik w domyślnym UI)
    if not self.link or not ChatEdit_InsertLink then return end
    local eb = ChatEdit_GetActiveWindow and ChatEdit_GetActiveWindow()
    if eb and eb.IsShown and eb:IsShown() then ChatEdit_InsertLink(self.link) end
  end)
  return b
end

-- ---------------------------------------------------------------------------
-- budowa okna
-- ---------------------------------------------------------------------------

function GUI:Create()
  local f = CreateFrame("Frame", "NavigatorRecFrame", UIParent)
  f:SetWidth(WIN_W)
  f:SetHeight(WIN_H)
  f:SetMovable(true)
  f:EnableMouse(true)
  f:RegisterForDrag("LeftButton")
  f:SetFrameStrata("HIGH")
  f:Hide()
  NR:StylePanel(f, 0.95)
  f:SetScript("OnDragStart", function(self) self:StartMoving() end)
  f:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local x, y = self:GetLeft(), self:GetTop()
    if x and y then
      NR.db.window = NR.db.window or {}
      NR.db.window.x, NR.db.window.y = x, y
    end
  end)
  if UISpecialFrames then tinsert(UISpecialFrames, "NavigatorRecFrame") end
  self.frame = f

  local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", 16, -12)
  title:SetText("|cff33ff99NavigatorRec|r")
  self.subtitle = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  self.subtitle:SetPoint("LEFT", title, "RIGHT", 10, -2)

  local close = CreateFrame("Button", "NavigatorRecCloseButton", f, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", -6, -6)
  close:SetScript("OnClick", function() f:Hide() end)

  -- przełącznik widoku: „Moje profesje" (to, co gracz ma w grze) / „Wszystkie"
  self.modeButtons = {}
  for i, key in ipairs({ "mine", "all", "gather", "train" }) do
    local b = MakeTextButton(f, i > 2 and LEFT_W or 88, 20)
    b:SetPoint("TOPLEFT", LEFT_X + (i == 2 and 92 or 0), i > 2 and -68 - (i - 3) * 24 or -44)
    b.modeKey = key
    b:SetScript("OnClick", function(self) GUI:SetMode(self.modeKey) end)
    self.modeButtons[i] = b
  end

  -- lewa kolumna: kategorie
  local profIdx = {}
  for pi in pairs(D.P) do tinsert(profIdx, pi) end
  sort(profIdx)
  local entries = { 0 }
  for _, pi in ipairs(profIdx) do tinsert(entries, pi) end

  self.profButtons = {}
  for i, pi in ipairs(entries) do
    local b = MakeCategoryRow(f, i)
    b.profIndex = pi
    b:SetScript("OnClick", function(self) GUI:SelectProfession(self.profIndex) end)
    self.profButtons[i] = b
  end

  -- kategorie zakładek z własną treścią („Zbieranie", „Nauka")
  self.catButtons = {}
  for mode, panel in pairs(PANELS) do
    local step = #panel.cats > 14 and 22 or 24
    self.catButtons[mode] = { step = step }
    for i, c in ipairs(panel.cats) do
      local b = MakeCategoryRow(f, i)
      b:SetHeight(step)
      b:ClearAllPoints()
      b:SetPoint("TOPLEFT", LEFT_X, PROF_Y - (i - 1) * step)
      b.cat = c.key
      b:SetScript("OnClick", function(self) GUI:SelectCategory(self.cat) end)
      b:Hide()
      self.catButtons[mode][i] = b
    end
  end

  self.dbInfo = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  self.dbInfo:SetPoint("TOPLEFT", LEFT_X, PROF_Y - #entries * 24 - 14)
  self.dbInfo:SetJustifyH("LEFT")
  self.dbInfo:SetWidth(LEFT_W)

  -- środkowa kolumna: wyszukiwanie, filtry, lista
  self.searchLabel = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  self.searchLabel:SetPoint("TOPLEFT", MID_X, -46)

  local search = CreateFrame("EditBox", "NavigatorRecSearchBox", f, "InputBoxTemplate")
  search:SetWidth(148)
  search:SetHeight(20)
  search:SetPoint("TOPLEFT", MID_X + 52, -44)
  search:SetAutoFocus(false)
  search:SetMaxLetters(40)
  search:SetScript("OnTextChanged", function(self)
    GUI.searchText = self:GetText() or ""
    GUI:ResetListScroll()
    GUI:RefreshList()
  end)
  search:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  search:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
  self.search = search

  local sortBtn = MakeTextButton(f, 132, 20)
  sortBtn:SetPoint("TOPLEFT", MID_X + 208, -44)
  sortBtn:SetScript("OnClick", function()
    NR.db.sort = (NR.db.sort == "name") and "skill" or "name"
    GUI:UpdateLabels()
    GUI:ResetListScroll()
    GUI:RefreshList()
  end)
  self.sortBtn = sortBtn

  self.filterButtons = {}
  local filters = { "all", "known", "unknown", "avail" }
  for i, key in ipairs(filters) do
    local b = MakeTextButton(f, 80, 20)
    b:SetPoint("TOPLEFT", MID_X + (i - 1) * 84, -68)
    b.filterKey = key
    b:SetScript("OnClick", function(self)
      local panel = GUI:Panel()
      if panel then
        NR.db[panel.filterDB] = panel.filters[self.filterKey]
      else
        NR.db.filter = self.filterKey
      end
      GUI:UpdateLabels()
      GUI:ResetListScroll()
      GUI:RefreshList()
    end)
    self.filterButtons[i] = b
  end

  self.npcLabel = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  self.npcLabel:SetPoint("TOPLEFT", MID_X, -94)
  self.npcLabel:SetTextColor(1, 0.82, 0)
  self.npcClear = MakeTextButton(f, 110, 18)
  self.npcClear:SetPoint("TOPRIGHT", f, "TOPLEFT", MID_X + MID_W - 4, -92)
  self.npcClear:SetScript("OnClick", function()
    if GUI:Mode() == "gather" then
      NR.Gather:ShowOnMap(NR.Gather:CategoryLayer(GUI.cat, GUI.list))
      return
    end
    GUI.npcFilter = nil
    GUI:UpdateLabels()
    GUI:ResetListScroll()
    GUI:RefreshList()
  end)

  -- Wiersze nie są dziećmi scrollframe (są pozycjonowane ręcznie) i leżą pod
  -- nim. Scrollframe ma włączone kółko myszy, więc to ono odbiera zdarzenia nad
  -- całą kolumną; sam nie ma EnableMouse, więc kliknięcia przechodzą przez
  -- niego do wierszy. Osobna ramka pod wierszami nie jest tu potrzebna.
  self.rows = {}
  for i = 1, NROWS do
    local row = MakeRecipeRow(f, MID_W - 24)
    row:SetPoint("TOPLEFT", MID_X, LIST_Y - (i - 1) * ROW_H)
    row:SetScript("OnClick", function(self)
      if self.entry then
        GUI:SelectEntry(self.entry.key)
      elseif self.sid then
        GUI:SelectRecipe(self.sid)
      end
    end)
    self.rows[i] = row
  end

  -- Scrollframe leży nad wierszami, więc to on dostaje kółko myszy jako pierwszy.
  -- Włączamy je wprost i podmieniamy szablonowy handler (przewijał o pół strony),
  -- żeby krok był zawsze taki sam: WHEEL_ROWS wierszy.
  --
  -- OnVerticalScroll podmieniamy tak samo jak robi to sam Blizzard w XML
  -- (np. FriendsFrame.xml, SkillFrame.xml): FauxScrollFrame_OnVerticalScroll
  -- ustawia offset i wywołuje nasze odświeżanie, a stan przycisków góra/dół
  -- utrzymuje FauxScrollFrame_Update wywoływane w GUI:UpdateRows.
  local scroll = CreateFrame("ScrollFrame", "NavigatorRecListScroll", f, "FauxScrollFrameTemplate")
  scroll:SetWidth(MID_W)
  scroll:SetHeight(NROWS * ROW_H)
  scroll:SetPoint("TOPLEFT", MID_X, LIST_Y)
  scroll:SetScript("OnVerticalScroll", function(self, offset)
    FauxScrollFrame_OnVerticalScroll(self, offset, ROW_H, function() GUI:UpdateRows() end)
  end)
  if scroll.EnableMouseWheel then scroll:EnableMouseWheel(true) end
  scroll:SetScript("OnMouseWheel", function(_, delta) GUI:Wheel(scroll, delta) end)
  self.scroll = scroll
  self.scrollBar = _G["NavigatorRecListScrollScrollBar"]
  OverrideBarButtons(self.scrollBar)

  -- prawa kolumna: szczegóły
  self.detailIcon = f:CreateTexture(nil, "ARTWORK")
  self.detailIcon:SetWidth(40)
  self.detailIcon:SetHeight(40)
  self.detailIcon:SetPoint("TOPLEFT", RIGHT_X, -44)
  self.detailIcon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  self.detailIcon:SetTexture(DEFAULT_ICON)

  self.detailName = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  self.detailName:SetPoint("TOPLEFT", RIGHT_X + 48, -42)
  self.detailName:SetJustifyH("LEFT")

  self.detailSub = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  self.detailSub:SetPoint("TOPLEFT", RIGHT_X + 48, -64)
  self.detailSub:SetJustifyH("LEFT")

  self.info1 = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  self.info1:SetPoint("TOPLEFT", RIGHT_X, -92)
  self.info1:SetJustifyH("LEFT")
  self.info2 = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  self.info2:SetPoint("TOPLEFT", RIGHT_X, -110)
  self.info2:SetJustifyH("LEFT")
  self.info3 = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  self.info3:SetPoint("TOPLEFT", RIGHT_X, -128)
  self.info3:SetJustifyH("LEFT")

  self.itemBtn = MakeItemButton(f)
  self.itemBtn:SetPoint("TOPLEFT", RIGHT_X, -148)
  self.itemBtn:SetWidth(RIGHT_W - 10)
  self.itemBtn:Hide()

  self.srcHeader = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  self.srcHeader:SetPoint("TOPLEFT", RIGHT_X, -178)
  self.srcHeader:SetJustifyH("LEFT")

  self.srcRows = {}
  for i = 1, NSRC do
    local row = MakeSourceRow(f, RIGHT_W - 24)
    row:SetPoint("TOPLEFT", RIGHT_X, SRC_Y - (i - 1) * ROW_H)
    row:SetScript("OnClick", function(self)
      if self.src then GUI:SourceClicked(self.src) end
    end)
    self.srcRows[i] = row
  end

  local sscroll = CreateFrame("ScrollFrame", "NavigatorRecSourceScroll", f, "FauxScrollFrameTemplate")
  sscroll:SetWidth(RIGHT_W)
  sscroll:SetHeight(NSRC * ROW_H)
  sscroll:SetPoint("TOPLEFT", RIGHT_X, SRC_Y)
  sscroll:SetScript("OnVerticalScroll", function(self, offset)
    FauxScrollFrame_OnVerticalScroll(self, offset, ROW_H, function() GUI:UpdateSourceRows() end)
  end)
  if sscroll.EnableMouseWheel then sscroll:EnableMouseWheel(true) end
  sscroll:SetScript("OnMouseWheel", function(_, delta) GUI:Wheel(sscroll, delta) end)
  self.srcScroll = sscroll
  self.srcScrollBar = _G["NavigatorRecSourceScrollScrollBar"]
  OverrideBarButtons(self.srcScrollBar)

  self.srcHint = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  self.srcHint:SetPoint("TOPLEFT", RIGHT_X, -560)
  self.srcHint:SetJustifyH("LEFT")

  self.status = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  self.status:SetPoint("BOTTOMLEFT", 14, 8)
  self.status:SetJustifyH("LEFT")

  -- komunikat w miejscu listy: brak wyników albo brak wykrytych profesji
  self.emptyHint = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  self.emptyHint:SetPoint("TOPLEFT", MID_X + 8, LIST_Y - 6)
  self.emptyHint:SetJustifyH("LEFT")
  self.emptyHint:SetWidth(MID_W - 24)
  self.emptyHint:Hide()
end

-- ---------------------------------------------------------------------------
-- etykiety zależne od języka i stanu
-- ---------------------------------------------------------------------------

-- Widok: "mine" (tylko wykryte profesje gracza), "all" (pełna baza) albo
-- zakładka z własną treścią: "gather" (Gather.lua) i "train" (Train.lua).
function GUI:Mode()
  local m = NR.db and NR.db.mode
  if m ~= "all" and not PANELS[m] then m = "mine" end
  return m
end

function GUI:Panel() return PANELS[self:Mode()] end

function GUI:SetMode(mode)
  if not self.frame then return end
  local panel = PANELS[mode]
  if mode ~= "all" and not panel then mode = "mine" end
  if NR.db then NR.db.mode = mode end
  if panel then self.cat, self.entryKey = NR.db[panel.catDB] or panel.default, nil end
  -- w widoku „moje" profesja spoza wykrytych nie ma sensu
  if mode == "mine" and self.prof and self.prof ~= 0 and not NR:HasProfession(self.prof) then
    self.prof = 0
    if NR.db then NR.db.prof = 0 end
  end
  self.npcFilter = nil
  self.selected = nil
  NR.selectedRecipe = nil
  self:UpdateLabels()
  self:ResetListScroll()
  self:RefreshList()
  self:RefreshDetails()
  if NR.Map then
    NR.Map:Update()
    NR.Map:UpdateModeButton()
  end
end

-- Liczy znane receptury w podanych profesjach (licznik „znane/wszystkie").
function GUI:CountKnown(profs)
  local n = 0
  local idx = NR.idx
  if not idx then return 0 end
  for _, pi in ipairs(profs or {}) do
    local l = idx.profRecipes[pi]
    if l then
      for _, sid in ipairs(l) do
        if NR:IsKnown(sid) then n = n + 1 end
      end
    end
  end
  return n
end

function GUI:UpdateEmptyHint()
  local hint = self.emptyHint
  if not hint then return end
  if self.list and #self.list > 0 then
    hint:Hide()
    return
  end
  if self:Panel() then
    hint:SetText(NR:T(self.searchText == "" and "ga_empty" or "ga_no_match"))
  elseif self:Mode() == "mine" and #NR:MyProfs() == 0 then
    hint:SetText(NR:T("no_profs"))
  else
    hint:SetText(NR:T("no_results"))
  end
  hint:Show()
end

function GUI:UpdateLabels()
  local f = self.frame
  if not f then return end

  self.subtitle:SetText(NR:T("subtitle"))
  self.searchLabel:SetText(NR:T("search_label"))
  self.sortBtn.label:SetText(NR:T((NR.db.sort == "name") and "sort_name" or "sort_skill"))

  local mode = self:Mode()
  local panel = self:Panel()
  for _, b in ipairs(self.filterButtons) do
    local key = panel and panel.filters[b.filterKey] or b.filterKey
    b.label:SetText(NR:T((panel and panel.prefix or "") .. "filter_" .. key))
    SetButtonActive(b, key == (NR.db[panel and panel.filterDB or "filter"] or "all"))
  end

  if self.modeButtons then
    self.modeButtons[1].label:SetText(NR:T("mode_mine"))
    self.modeButtons[2].label:SetText(NR:T("mode_all"))
    self.modeButtons[3].label:SetText(NR:T("mode_gather"))
    self.modeButtons[4].label:SetText(NR:T("mode_train"))
    for _, b in ipairs(self.modeButtons) do
      SetButtonActive(b, b.modeKey == mode)
    end
  end

  for key, buttons in pairs(self.catButtons) do
    for _, b in ipairs(buttons) do
      if key == mode then
        b.icon:SetTexture(panel:CatIcon(b.cat))
        b.name:SetText(panel:CatName(b.cat))
        b.count:SetText(panel:CatCount(b.cat))
        if b.cat == self.cat then b.sel:Show() else b.sel:Hide() end
        b:Show()
      else
        b:Hide()
      end
    end
  end
  if panel then
    for _, b in ipairs(self.profButtons) do b:Hide() end
    self:UpdatePanelLabels(panel)
    return
  end

  local total = 0
  for _, l in pairs(NR.idx.profRecipes) do total = total + #l end
  self.totalRecipes = total

  -- w widoku „moje" pokazujemy tylko wykryte profesje i licznik znane/wszystkie
  local myProfs = NR:MyProfs()
  local mySet = {}
  for _, pi in ipairs(myProfs) do mySet[pi] = true end
  local myKnown, myTotal = 0, 0
  if mode == "mine" then
    myKnown = self:CountKnown(myProfs)
    for _, pi in ipairs(myProfs) do
      local l = NR.idx.profRecipes[pi]
      myTotal = myTotal + (l and #l or 0)
    end
  end

  local row = 0
  for _, b in ipairs(self.profButtons) do
    local pi = b.profIndex
    local visible = (mode == "all") or pi == 0 or mySet[pi] == true
    if not visible then
      b:Hide()
    else
      row = row + 1
      b:ClearAllPoints()
      b:SetPoint("TOPLEFT", LEFT_X, PROF_Y - (row - 1) * 24)
      if pi == 0 then
        b.icon:SetTexture(ALL_ICON)
        if mode == "all" then
          b.name:SetText(NR:T("all_profs"))
          b.count:SetText(tostring(total))
        else
          b.name:SetText(NR:T("my_all"))
          b.count:SetText(myKnown .. "/" .. myTotal)
        end
      else
        b.icon:SetTexture(NR:GetProfessionIcon(pi))
        b.name:SetText(NR:GetProfessionName(pi))
        local l = NR.idx.profRecipes[pi]
        local tn = l and #l or 0
        if mode == "all" then
          b.count:SetText(tostring(tn))
        else
          b.count:SetText(self:CountKnown({ pi }) .. "/" .. tn)
        end
      end
      if pi == (self.prof or 0) then b.sel:Show() else b.sel:Hide() end
      b:Show()
    end
  end
  self.dbInfo:SetPoint("TOPLEFT", LEFT_X, PROF_Y - row * 24 - 14)

  if self.npcFilter then
    local n = D.N[self.npcFilter]
    self.npcLabel:SetText(format(NR:T("npc_filter"), (n and n.n) or ("#" .. self.npcFilter)))
    self.npcClear.label:SetText(NR:T("clear_filter"))
    self.npcClear:Show()
  else
    self.npcLabel:SetText("")
    self.npcClear:Hide()
  end

  local nR, nN, nI = 0, 0, 0
  for _ in pairs(D.R) do nR = nR + 1 end
  for _ in pairs(D.N) do nN = nN + 1 end
  for _ in pairs(D.I) do nI = nI + 1 end
  self.dbInfo:SetText(format(NR:T("db_info"),
    (D.meta and D.meta.tdb) or "?", nR, nN, nI))

  self.srcHint:SetText(NR:T("click_for_map"))
  self:UpdateStatus()
  -- po zmianie języka panel szczegółów i lista źródeł muszą się odświeżyć,
  -- inaczej zostają w poprzednim języku aż do wybrania innej receptury
  if self.selected then self:RefreshDetails() end
end

function GUI:UpdatePanelLabels(panel)
  local text, warning = panel:Summary(self.cat)
  local map = panel == NR.Gather and self.cat ~= "smelt"
  NR:FitText(self.npcLabel, text, map and MID_W - 124 or MID_W, map and 40 or 60)
  if not map then
    self.npcClear:Hide()
  else
    self.npcClear.label:SetText(NR:T("ga_on_map"))
    self.npcClear:Show()
  end
  self.panelNote = warning
  local buttons = self.catButtons[self:Mode()]
  self.dbInfo:SetPoint("TOPLEFT", LEFT_X, PROF_Y - #buttons * buttons.step - 12)
  self.dbInfo:SetText(NR:T(panel.prefix .. "legend"))
  self.srcHint:SetText(NR:T(panel.prefix .. "click"))
  self:UpdateStatus()
end

function GUI:UpdateStatus()
  if not self.status then return end
  if self:Panel() then
    self.status:SetText(self.panelNote or NR:T("ga_status", #(self.list or {})))
    return
  end
  self.status:SetText(format(NR:T("status"),
    self.totalRecipes or 0, #(self.list or {})))
end

-- ---------------------------------------------------------------------------
-- lista receptur
-- ---------------------------------------------------------------------------

function GUI:BuildList()
  local panel = self:Panel()
  if panel then
    self.list = panel:List(self.cat, NR.db[panel.filterDB] or "all",
      NR:Normalize(self.searchText or ""), NR.db.sort == "name")
    return
  end
  local idx = NR.idx
  local list = {}
  local filter = NR.db.filter or "all"
  local search = self.searchText and NR:Normalize(self.searchText) or ""
  local npcFilter = self.npcFilter
  local prof = self.prof or 0
  local mode = self:Mode()
  -- w widoku „moje" profesja spoza wykrytych nie może zawęzić listy
  if mode == "mine" and prof ~= 0 and not NR:HasProfession(prof) then prof = 0 end

  local function consider(sid)
    local r = D.R[sid]
    if not r then return end
    if prof ~= 0 and r.p ~= prof then return end
    if npcFilter then
      local rs = idx.recipeNPCs[sid]
      if not (rs and rs[npcFilter]) then return end
    end
    if search ~= "" then
      local hit = string.find(NR:GetNormalizedRecipeName(sid), search, 1, true) ~= nil
      if not hit and r.c then
        hit = string.find(NR:Normalize(NR:GetItemName(r.c)), search, 1, true) ~= nil
      end
      if not hit then return end
    end
    if filter ~= "all" then
      local known = NR:IsKnown(sid)
      if filter == "known" and not known then return end
      if filter == "unknown" and known then return end
      if filter == "avail" then
        if known then return end
        local my = NR.skills and NR.skills[r.p]
        if not my or not r.s or my < r.s then return end
      end
    end
    tinsert(list, sid)
  end

  local scope = 0
  if npcFilter then
    local l = idx.npcRecipes[npcFilter]
    scope = l and #l or 0
    if l then
      for _, sid in ipairs(l) do consider(sid) end
    end
  elseif prof ~= 0 then
    local l = idx.profRecipes[prof]
    scope = l and #l or 0
    if l then
      for _, sid in ipairs(l) do consider(sid) end
    end
  elseif mode == "mine" then
    for _, pi in ipairs(NR:MyProfs()) do
      local l = idx.profRecipes[pi]
      if l then
        scope = scope + #l
        for _, sid in ipairs(l) do consider(sid) end
      end
    end
  else
    for pi in pairs(D.P) do
      local l = idx.profRecipes[pi]
      if l then
        scope = scope + #l
        for _, sid in ipairs(l) do consider(sid) end
      end
    end
  end
  self.totalRecipes = scope

  if NR.db.sort == "name" then
    sort(list, function(a, b)
      local na, nb = NR:GetRecipeName(a), NR:GetRecipeName(b)
      if na ~= nb then return na < nb end
      return a < b
    end)
  else
    sort(list, function(a, b)
      local sa = D.R[a].s or 0
      local sb = D.R[b].s or 0
      if sa ~= sb then return sa < sb end
      local na, nb = NR:GetRecipeName(a), NR:GetRecipeName(b)
      if na ~= nb then return na < nb end
      return a < b
    end)
  end

  self.list = list
end

-- Przewijanie kółkiem myszy: przesuwa pasek przewijania o WHEEL_ROWS wierszy.
-- Wywołują je oba scrollframe'y (kółko dostaje ten, który jest pod kursorem).
-- Pasek ma własny OnValueChanged z szablonu, który wywołuje SetVerticalScroll
-- na scrollframe, a to z kolei nasz OnVerticalScroll.
function GUI:Wheel(scroll, delta)
  if not scroll or not delta then return end
  local bar = (scroll == self.srcScroll) and self.srcScrollBar or self.scrollBar
  if not bar or not bar.SetValue or not bar.GetValue then return end
  local step = ROW_H * WHEEL_ROWS
  bar:SetValue((bar:GetValue() or 0) + ((delta > 0 and -1) or 1) * step)
end

-- Nowa zawartość listy (profesja, filtr, sortowanie, wyszukiwanie) zaczyna się
-- od góry — inaczej po zmianie kryteriów użytkownik ląduje w połowie listy.
function GUI:ResetListScroll()
  if not self.scroll then return end
  FauxScrollFrame_SetOffset(self.scroll, 0)
  if self.scrollBar then self.scrollBar:SetValue(0) end
end

function GUI:UpdateRows()
  if not self.frame then return end
  local list = self.list or {}
  local offset = FauxScrollFrame_GetOffset(self.scroll) or 0
  local maxOffset = max(0, #list - NROWS)
  if offset > maxOffset then
    offset = maxOffset
    FauxScrollFrame_SetOffset(self.scroll, offset)
    if self.scrollBar then self.scrollBar:SetValue(offset * ROW_H) end
  end

  for i = 1, NROWS do
    local row = self.rows[i]
    local sid = list[offset + i]
    row.entry = nil
    if type(sid) == "table" then
      row.sid, row.entry = nil, sid
      self:Panel():FillRow(row, sid)
      if sid.key == self.entryKey then row.sel:Show() else row.sel:Hide() end
      row:Show()
    elseif sid then
      local r = D.R[sid]
      row.sid = sid
      row.icon:SetTexture(NR:GetRecipeIcon(sid))
      NR:FitText(row.name, NR:GetRecipeName(sid), ROW_NAME_W, 44)
      local cr, cg, cb = NR:QualityColor(NR:GetRecipeQuality(sid))
      row.name:SetTextColor(cr, cg, cb)
      if r.s then
        row.skill:SetText(tostring(r.s))
        local sr, sg, sb = NR:SkillColor(r.p, sid)
        row.skill:SetTextColor(sr, sg, sb)
      else
        row.skill:SetText("")
      end
      if NR:IsKnown(sid) then row.known:Show() else row.known:Hide() end
      if sid == self.selected then row.sel:Show() else row.sel:Hide() end
      row:Show()
    else
      row.sid = nil
      row:Hide()
    end
  end

  FauxScrollFrame_Update(self.scroll, #list, NROWS, ROW_H)
  self:UpdateStatus()
  self:UpdateEmptyHint()
end

function GUI:RefreshList()
  if not self.frame then return end
  self:BuildList()
  self:UpdateRows()
end

function GUI:ScrollToRecipe(sid)
  local idx
  for i, s in ipairs(self.list or {}) do
    if s == sid then idx = i break end
  end
  if not idx then return end
  local offset = max(0, min(idx - 1, #self.list - NROWS))
  FauxScrollFrame_SetOffset(self.scroll, offset)
  if self.scrollBar then self.scrollBar:SetValue(offset * ROW_H) end
  self:UpdateRows()
end

-- ---------------------------------------------------------------------------
-- szczegóły receptury i źródła
-- ---------------------------------------------------------------------------

local function WhereText(nid)
  local n = D.N[nid]
  local spot = NR:GetBestSpot(nid)
  if spot then
    local zone = NR:GetZoneName(spot.a)
    local where = format("%s (%.1f, %.1f)", zone, spot.x, spot.y)
    -- punkt główny bywa oznaczony jako niepewne piętro albo strefa przybliżona:
    -- wiersz źródła musi to powiedzieć, tak jak tooltip pinu
    if spot.u then where = where .. " [" .. NR:T("uncertain") .. "]" end
    if spot.z then where = where .. " [" .. NR:T("uncertain_zone") .. "]" end
    return where, spot, zone
  end
  if n and n.mp and D.MAPS then
    local m = D.MAPS[n.mp[1]]
    if m and m.n then
      local mn = NR:Plain(m.n)
      return mn .. " (" .. NR:T("no_pin") .. ")", nil, mn
    end
  end
  return NR:T("no_pin"), nil, NR:T("no_pin")
end

local function VendorEntry(nid, sid)
  local n = D.N[nid]
  local name = NR:Plain((n and n.n) or ("NPC #" .. nid))
  local where, spot, zone = WhereText(nid)
  local txt = name .. " - " .. where
  local entry = NR:GetVendorEntry(nid, sid)
  local icon
  if entry then
    local it = D.I[entry.i]
    icon = NR:GetItemIcon(entry.i)
    if it and it.b and it.b > 0 then
      txt = txt .. " - " .. NR:FormatMoney(it.b)
    end
    if entry.c and entry.c > 0 then
      local c = D.C[entry.c]
      if c then
        local parts = {}
        if c.i then
          for _, pair in ipairs(c.i) do
            tinsert(parts, format("%dx %s", pair[2], NR:GetItemName(pair[1])))
          end
        end
        if c.h and c.h > 0 then tinsert(parts, format("%d %s", c.h, NR:T("honor"))) end
        if c.p and c.p > 0 then tinsert(parts, format("%d %s", c.p, NR:T("arena"))) end
        if #parts > 0 then txt = txt .. " + " .. table.concat(parts, ", ") end
      end
    end
    if entry.e and entry.e > 0 then
      local ev = D.E[entry.e]
      if ev then txt = txt .. " [" .. format(NR:T("event_only"), NR:Plain(ev)) .. "]" end
    end
    if it and it.rf then
      txt = txt .. " [" .. format(NR:T("rep_req"),
        NR:FactionName(it.rf), NR:StandingName(it.rf, it.rr)) .. "]"
    end
  end
  return {
    kind = "vendor", text = txt, icon = icon or NR:GetRecipeIcon(sid),
    color = { 1, 0.85, 0.3 }, spot = spot, sortKey = zone .. "\001" .. name,
  }
end

local function TrainerEntry(nid, sid, profIdx)
  local n = D.N[nid]
  local name = NR:Plain((n and n.n) or ("NPC #" .. nid))
  local where, spot, zone = WhereText(nid)
  local txt = name .. " - " .. where
  local m, l = NR:GetTrainerCost(nid, sid)
  if m and m > 0 then
    txt = txt .. " - " .. format(NR:T("cost_fmt"), NR:FormatMoney(m))
  end
  if l and l > 0 then
    txt = txt .. " (" .. format(NR:T("level_fmt"), l) .. ")"
  end
  return {
    kind = "trainer", text = txt, icon = NR:GetProfessionIcon(profIdx),
    color = { 0.5, 0.8, 1 }, spot = spot, sortKey = zone .. "\001" .. name,
  }
end

local function QuestEntry(qid, sid)
  local q = D.Q[qid]
  local txt = NR:Plain((q and q.n) or ("Quest #" .. qid))
  if q and q.l and q.l > 0 then
    txt = txt .. " (" .. format(NR:T("level_fmt"), q.l) .. ")"
  end
  local spot
  if q and q.g and q.g ~= 0 then
    local g = D.N[q.g]
    if g and g.n then txt = txt .. " - " .. format(NR:T("from_npc"), NR:Plain(g.n)) end
    spot = NR:GetBestSpot(q.g)
  end
  return {
    kind = "quest", text = txt, icon = NR:GetRecipeIcon(sid),
    color = { 0.5, 1, 0.5 }, spot = spot,
  }
end

local function DropEntry(d, sid)
  local name
  local zones = {}
  if d.k == 1 then
    local m = D.M[d.n]
    name = NR:Plain((m and m.n) or ("#" .. d.n))
    if m and m.a then
      for _, wid in ipairs(m.a) do tinsert(zones, NR:GetZoneName(wid)) end
    end
  elseif d.k == 2 then
    local g = D.G[d.n]
    name = NR:Plain((g and g.n) or ("#" .. d.n))
    if g and g.a then
      for _, wid in ipairs(g.a) do tinsert(zones, NR:GetZoneName(wid)) end
    end
  elseif d.k == 3 then
    name = NR:GetItemName(d.n)
  else
    name = NR:Plain(NR.idx.areaNames[d.n] or ("#" .. d.n))
  end
  local txt = name
  if #zones > 0 then
    local shown = {}
    for i = 1, min(#zones, 3) do tinsert(shown, zones[i]) end
    txt = txt .. " - " .. table.concat(shown, ", ")
    if #zones > 3 then txt = txt .. "..." end
  end
  if d.h and d.h > 0 then
    txt = txt .. " - " .. format(NR:T("chance_fmt"), tostring(d.h))
  end
  return {
    kind = "drop", text = txt, icon = NR:GetRecipeIcon(sid),
    color = { 0.95, 0.95, 0.95 },
  }
end

local function DiscoverEntry(x, sid)
  -- reqspell = 0 (albo zaklęcie, którego klient nie zna) znaczy, że nie ma czego
  -- nazwać: zamiast surowego „#0” pokazujemy samo „Odkrycie”.
  local bname
  if x.r and x.r > 0 and GetSpellInfo then bname = NR:Plain(GetSpellInfo(x.r)) end
  local txt
  if bname then
    txt = format(NR:T("discover_fmt"), bname, x.s or 0)
  else
    txt = NR:T("src_discover")
    if x.s and x.s > 0 then
      txt = txt .. " (" .. format(NR:T("req_skill"), tostring(x.s)) .. ")"
    end
  end
  if x.h and x.h > 0 then
    txt = txt .. " - " .. format(NR:T("chance_fmt"), tostring(x.h))
  end
  local icon
  if x.r and x.r > 0 then icon = NR:GetSpellIcon(x.r) end
  return {
    kind = "discover", text = txt, icon = icon or NR:GetRecipeIcon(sid),
    color = { 0.8, 0.6, 1 },
  }
end

local function SortByKey(list)
  sort(list, function(a, b)
    local ka, kb = a.sortKey or a.text, b.sortKey or b.text
    if ka ~= kb then return ka < kb end
    return false
  end)
end

function GUI:BuildSources(sid)
  local r = D.R[sid]
  local out = {}
  if not r then return out end

  if r.v then
    local vendors = {}
    for _, nid in ipairs(r.v) do tinsert(vendors, VendorEntry(nid, sid)) end
    SortByKey(vendors)
    for _, e in ipairs(vendors) do tinsert(out, e) end
  end
  if r.t then
    local trainers = {}
    for _, nid in ipairs(r.t) do tinsert(trainers, TrainerEntry(nid, sid, r.p)) end
    SortByKey(trainers)
    for _, e in ipairs(trainers) do tinsert(out, e) end
  end
  if r.q then
    for _, qid in ipairs(r.q) do tinsert(out, QuestEntry(qid, sid)) end
  end
  if r.d then
    for _, d in ipairs(r.d) do tinsert(out, DropEntry(d, sid)) end
    local dn = r.dn or #r.d
    if dn > #r.d then
      tinsert(out, {
        kind = "more", text = format(NR:T("and_more_sources"), dn - #r.d),
        icon = DEFAULT_ICON, color = { 0.6, 0.6, 0.6 },
      })
    end
  end
  if r.x then tinsert(out, DiscoverEntry(r.x, sid)) end
  if r.b then
    tinsert(out, {
      kind = "basic", text = NR:T("basic_text"),
      icon = NR:GetProfessionIcon(r.p), color = { 0.7, 0.7, 0.7 },
    })
  end
  if #out == 0 then
    tinsert(out, {
      kind = "none", text = NR:T("no_sources"),
      icon = DEFAULT_ICON, color = { 0.85, 0.5, 0.5 },
    })
  end
  return out
end

function GUI:UpdateSourceRows()
  if not self.frame then return end
  local srcs = self.sources or {}
  local offset = FauxScrollFrame_GetOffset(self.srcScroll) or 0
  local maxOffset = max(0, #srcs - NSRC)
  if offset > maxOffset then
    offset = maxOffset
    FauxScrollFrame_SetOffset(self.srcScroll, offset)
    if self.srcScrollBar then self.srcScrollBar:SetValue(offset * ROW_H) end
  end

  for i = 1, NSRC do
    local row = self.srcRows[i]
    local s = srcs[offset + i]
    if s then
      row.src = s
      row.icon:SetTexture(s.icon ~= false and (s.icon or DEFAULT_ICON) or nil)
      NR:FitText(row.text, s.text, SRC_TEXT_W, 62)
      local c = s.color or { 1, 1, 1 }
      row.text:SetTextColor(c[1], c[2], c[3])
      if s.spot or s.layer or s.go or s.npc then row.hl:Show() else row.hl:Hide() end
      row:Show()
    else
      row.src = nil
      row:Hide()
    end
  end

  FauxScrollFrame_Update(self.srcScroll, #srcs, NSRC, ROW_H)
end

-- Prawy panel zakładek „Zbieranie" i „Nauka".
function GUI:RefreshEntry()
  local panel = self:Panel()
  local e = self.entryKey and panel.byKey and panel.byKey[self.entryKey]
  if e and panel == NR.Gather and e.cat ~= self.cat then e = nil end
  if self.sourcesFor ~= (e and e.key or panel.prefix) then
    self.sourcesFor = e and e.key or panel.prefix
    FauxScrollFrame_SetOffset(self.srcScroll, 0)
    if self.srcScrollBar then self.srcScrollBar:SetValue(0) end
  end
  local d = e and panel:Details(e) or {
    name = panel:CatName(self.cat), icon = panel:CatIcon(self.cat), sub = NR:T("ga_select"), color = { 0.75, 0.75, 0.75 },
    info1 = "", info2 = "", info3 = "", sources = {},
  }
  self.detailIcon:SetTexture(d.icon or DEFAULT_ICON)
  NR:FitText(self.detailName, d.name, DETAIL_NAME_W)
  self.detailName:SetTextColor(1, 1, 1)
  self.detailSub:SetText(d.sub)
  self.detailSub:SetTextColor(d.color[1], d.color[2], d.color[3])
  self.info1:SetText(d.info1)
  self.info2:SetText(d.info2)
  self.info3:SetText(d.info3)
  self:ShowItem(d.item)
  self.srcHeader:SetText(e and NR:T(panel.prefix .. "details") or "")
  self.sources = d.sources
  self:UpdateSourceRows()
end

function GUI:ShowItem(itemID, sid)
  if not itemID then
    self.itemBtn:Hide()
    return
  end
  self.itemBtn.itemID = itemID
  local link
  if GetItemInfo then
    local _, l = GetItemInfo(itemID)
    link = l
  end
  self.itemBtn.link = link
  self.itemBtn.icon:SetTexture(NR:GetItemIcon(itemID) or (sid and NR:GetRecipeIcon(sid)) or DEFAULT_ICON)
  NR:FitText(self.itemBtn.text, NR:GetItemName(itemID), ITEM_TEXT_W)
  local qr, qg, qb = NR:QualityColor(NR:GetItemQuality(itemID))
  self.itemBtn.text:SetTextColor(qr, qg, qb)
  self.itemBtn:Show()
end

function GUI:RefreshDetails()
  if not self.frame then return end
  if self:Panel() then
    self:RefreshEntry()
    return
  end
  local sid = self.selected
  local r = sid and D.R[sid]

  if sid ~= self.sourcesFor then
    -- inna receptura: lista źródeł zaczyna się od góry
    self.sourcesFor = sid
    FauxScrollFrame_SetOffset(self.srcScroll, 0)
    if self.srcScrollBar then self.srcScrollBar:SetValue(0) end
  end

  if not r then
    self.detailIcon:SetTexture(DEFAULT_ICON)
    self.detailName:SetText(NR:T("title"))
    self.detailName:SetTextColor(1, 1, 1)
    self.detailSub:SetText(NR:T("select_recipe"))
    self.detailSub:SetTextColor(0.75, 0.75, 0.75)
    self.info1:SetText("")
    self.info2:SetText("")
    self.info3:SetText("")
    self.itemBtn:Hide()
    self.srcHeader:SetText(NR:T("sources", 0))
    self.sources = {}
    self:UpdateSourceRows()
    return
  end

  self.detailIcon:SetTexture(NR:GetRecipeIcon(sid))
  NR:FitText(self.detailName, NR:GetRecipeName(sid), DETAIL_NAME_W)
  local cr, cg, cb = NR:QualityColor(NR:GetRecipeQuality(sid))
  self.detailName:SetTextColor(cr, cg, cb)

  local known = NR:IsKnown(sid)
  self.detailSub:SetText(NR:GetProfessionName(r.p) .. "   |   " ..
    (known and NR:T("known") or NR:T("unknown")))
  if known then
    self.detailSub:SetTextColor(0.4, 1, 0.4)
  else
    self.detailSub:SetTextColor(0.85, 0.85, 0.85)
  end

  local itemID
  if r.c then
    itemID = r.c
    self.info1:SetText(NR:T("crafts") .. " " .. NR:GetItemName(r.c))
  elseif r.e then
    self.info1:SetText(NR:T("spell") .. " " .. NR:GetRecipeName(sid))
  else
    self.info1:SetText("")
  end

  self.info2:SetText(format(NR:T("req_skill"),
    r.s and tostring(r.s) or NR:T("req_unknown")))

  if r.y or r.z then
    local parts = {}
    if r.s then tinsert(parts, "|cffff7f00" .. r.s .. "|r") end
    if r.y then tinsert(parts, "|cffffff00" .. r.y .. "|r") end
    if r.g then tinsert(parts, "|cff40ff40" .. r.g .. "|r") end
    if r.z then tinsert(parts, "|cff9d9d9d" .. r.z .. "|r") end
    self.info3:SetText(NR:T("difficulty") .. " " .. table.concat(parts, " / "))
  else
    self.info3:SetText("")
  end

  self:ShowItem(itemID, sid)

  self.sources = self:BuildSources(sid)
  self.srcHeader:SetText(NR:T("sources", #self.sources))
  self:UpdateSourceRows()
end

function GUI:SelectRecipe(sid)
  local r = D.R[sid]
  if not r or not self.frame then return end
  self.selected = sid
  NR.selectedRecipe = sid
  self:UpdateRows()
  self:RefreshDetails()
  if NR.Map then
    NR.Map:Update()
    NR.Map:UpdateModeButton()
  end

  -- dociągnij dane przedmiotów z serwera i odśwież panel
  local need = false
  if r.c and not NR:ItemCached(r.c) then
    NR:RequestItem(r.c)
    need = true
  end
  if r.i then
    for _, it in ipairs(r.i) do
      if not NR:ItemCached(it) then
        NR:RequestItem(it)
        need = true
      end
    end
  end
  if need then
    NR:After(0.6, function()
      if GUI.selected == sid then GUI:RefreshDetails() end
    end)
  end
end

function GUI:SourceClicked(src)
  if not src then return end
  if src.layer then
    NR.Gather:ShowOnMap(src.layer, src.wid)
    return
  elseif src.npc then
    NR.Train:ShowNPC(src)
    return
  elseif src.go then
    if self:Mode() == "gather" then self:ShowGather(src.go.cat, src.go.key) else self:SelectEntry(src.go.key) end
    return
  elseif not src.spot and self:Panel() and not src.sid then
    return
  end
  if not src.spot then
    NR:Print(NR:T("msg_no_pin"))
    return
  end
  if NR.Map then
    self.frame:Hide()
    NR.layer = nil   -- piny zbierania zasłaniałyby wskazanego NPC
    NR.focus = nil
    NR.Map:ShowArea(src.spot.a, src.spot.v, src.sid or self.selected)
  end
end

-- ---------------------------------------------------------------------------
-- nawigacja i widoczność
-- ---------------------------------------------------------------------------

function GUI:SelectProfession(pi)
  if not self.frame then return end
  -- wybór profesji, której gracz nie ma, ma sens tylko w pełnej bazie
  if self:Mode() ~= "all" then
    NR.db.mode = (pi == 0 or NR:HasProfession(pi)) and "mine" or "all"
  end
  self.prof = pi
  NR.db.prof = pi
  self.npcFilter = nil
  self.selected = nil
  NR.selectedRecipe = nil
  self:UpdateLabels()
  self:ResetListScroll()
  self:RefreshList()
  self:RefreshDetails()
  if NR.Map then
    NR.Map:Update()
    NR.Map:UpdateModeButton()
  end
end

-- Kategoria zakładki „Zbieranie" albo „Nauka".
function GUI:SelectCategory(cat)
  local panel = self:Panel()
  if not self.frame or not panel then return end
  self.cat = cat
  NR.db[panel.catDB] = cat
  self.entryKey = nil
  self:UpdateLabels()
  self:ResetListScroll()
  self:RefreshList()
  self:RefreshDetails()
end

function GUI:SelectEntry(key)
  self.entryKey = key
  self:UpdateRows()
  self:RefreshDetails()
end

-- Otwiera okno na zakładce „Zbieranie", opcjonalnie z wybraną pozycją.
function GUI:ShowGather(cat, key) self:ShowPanel("gather", cat, key) end

function GUI:ShowPanel(mode, cat, key)
  if not self.frame then return end
  if self:Mode() ~= mode then self:SetMode(mode) end
  if cat and cat ~= self.cat then self:SelectCategory(cat) end
  if key then
    self.searchText = ""
    if self.search then self.search:SetText("") end
    self.entryKey = key
  end
  self:Show()
  self:RefreshDetails()
  if not key then return end
  local at
  for pass = 1, 2 do
    for i, e in ipairs(self.list) do
      if e.key == key then at = i break end
    end
    if at or pass == 2 then break end
    -- pozycja poza filtrem: pokazujemy pełną listę
    NR.db[PANELS[mode].filterDB] = "all"
    self:UpdateLabels()
    self:RefreshList()
  end
  if not at then return end
  local offset = max(0, min(at - 1, #self.list - NROWS))
  FauxScrollFrame_SetOffset(self.scroll, offset)
  if self.scrollBar then self.scrollBar:SetValue(offset * ROW_H) end
  self:UpdateRows()
end

function GUI:SetSearch(text)
  self.searchText = text or ""
  if self.search then self.search:SetText(self.searchText) end
  self:ResetListScroll()
  self:RefreshList()
end

function GUI:RestorePos()
  local f = self.frame
  if not f then return end
  local p = NR.db and NR.db.window
  f:ClearAllPoints()
  if p and p.x and p.y then
    f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", p.x, p.y)
  else
    f:SetPoint("CENTER", UIParent, "CENTER")
  end
end

function GUI:Show()
  if not self.frame then return end
  self:RestorePos()
  self.frame:Show()
  -- Otwarcie okna to dobry moment na ponowke, jesli skany nic nie znalazly:
  -- ksiazka albo okno rzemiosla mogly byc gotowe dopiero teraz.
  if NR.RescanIfEmpty then NR:RescanIfEmpty() end
  self:UpdateLabels()
  self:RefreshList()
  if self.selected or self:Panel() then self:RefreshDetails() end
end

function GUI:Hide()
  if self.frame then self.frame:Hide() end
end

function GUI:Toggle()
  if not self.frame then return end
  if self.frame:IsShown() then
    self.frame:Hide()
  else
    self:Show()
  end
end

function GUI:ShowRecipe(sid)
  local r = D.R[sid]
  if not r or not self.frame then return end
  -- receptura spoza wykrytych profesji wymaga pełnej bazy
  if self:Mode() ~= "all" then
    NR.db.mode = NR:HasProfession(r.p) and "mine" or "all"
  end
  self.prof = r.p
  NR.db.prof = r.p
  self.npcFilter = nil
  NR.db.filter = "all"
  self.searchText = ""
  if self.search then self.search:SetText("") end
  self:Show()
  self:SelectRecipe(sid)
  self:ScrollToRecipe(sid)
end

function GUI:ShowNPC(nid)
  if not D.N[nid] or not self.frame then return end
  -- przeglądanie receptur konkretnego NPC to zawsze pełna baza
  if NR.db then NR.db.mode = "all" end
  self.npcFilter = nid
  self.prof = 0
  NR.db.prof = 0
  NR.db.filter = "all"
  self.searchText = ""
  if self.search then self.search:SetText("") end
  self.selected = nil
  NR.selectedRecipe = nil
  self:ResetListScroll()
  self:Show()
  self:RefreshDetails()
end

function GUI:Init()
  if self.inited then return end
  if not (D and NR.idx) then return end
  self.inited = true
  self.prof = NR.db.prof or 0
  local panel = self:Panel()
  if panel then self.cat = NR.db[panel.catDB] or panel.default end
  self.searchText = ""
  self.list = {}
  self.sources = {}
  self:Create()
  self:RestorePos()
  self:UpdateLabels()
  self:RefreshList()
  self:RefreshDetails()
end
