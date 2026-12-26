-- NavigatorRec — piny na mapie świata, współrzędne gracza i kursora.
local addonName, ns = ...
local NR = ns
local D = NR.Data

local Map = {}
NR.Map = Map

local tinsert, format = table.insert, string.format
local lower = string.lower

local PIN_SIZE = 22
local pins = {}

local function GetPin(i)
  local p = pins[i]
  if p then return p end
  p = CreateFrame("Button", "NavigatorRecPin" .. i, WorldMapButton)
  p:SetWidth(PIN_SIZE)
  p:SetHeight(PIN_SIZE)
  p:SetFrameLevel(WorldMapButton:GetFrameLevel() + 6)
  p:RegisterForClicks("LeftButtonUp", "RightButtonUp")

  p.bg = p:CreateTexture(nil, "BACKGROUND")
  p.bg:SetAllPoints()
  p.icon = p:CreateTexture(nil, "ARTWORK")
  p.icon:SetPoint("TOPLEFT", 2, -2)
  p.icon:SetPoint("BOTTOMRIGHT", -2, 2)
  p.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  p.hl = p:CreateTexture(nil, "OVERLAY")
  p.hl:SetAllPoints()
  p.hl:SetTexture(1, 1, 1, 0.35)
  p.hl:Hide()

  p:SetScript("OnEnter", function(self) Map:PinOnEnter(self) end)
  p:SetScript("OnLeave", function()
    local tip = NR:GetTip()
    if tip then tip:Hide() end
  end)
  p:SetScript("OnClick", function(self, button) Map:PinOnClick(self, button) end)

  pins[i] = p
  return p
end

-- ---------------------------------------------------------------------------
-- rozpoznawanie wyświetlanego obszaru i piętra
-- ---------------------------------------------------------------------------

function Map:GetArea()
  if not (GetCurrentMapAreaID and D and NR.idx) then return nil end
  local id = GetCurrentMapAreaID()
  if id and id > 0 then
    local wid, area = NR:ResolveArea(id - 1)
    if area then return wid, area, NR:ActiveVariant(area) end
  end
  -- widok kontynentu (GetCurrentMapAreaID() == 0) albo nieznany obszar:
  -- rozpoznajemy po nazwie pliku mapy
  if GetMapInfo then
    local file = GetMapInfo()
    if file then
      local key = lower(file)
      local wid = NR.idx.areaByFile[key] or NR.idx.areaByFileAny[key]
      if wid then
        local area = D.A[wid]
        if area then
          if area.a == 0 then return wid, area, 0 end
          return wid, area, NR:ActiveVariant(area)
        end
      end
    end
  end
  return nil
end

-- ---------------------------------------------------------------------------
-- piny
-- ---------------------------------------------------------------------------

function Map:Update()
  if not (WorldMapButton and WorldMapFrame) then return end
  if not NR.idx then return end

  local wid, area, variant = self:GetArea()
  self.currentAreaID = wid
  self.currentVariant = variant
  NR.currentAreaID = wid

  self:UpdateGatherPins(wid, variant)
  self:UpdateGatherButton()

  local show = {}
  local mode = (NR.db and NR.db.mapMode) or "all"
  -- warstwa zbierania ma setki punktów: piny receptur by się w niej gubiły
  if wid and mode ~= "off" and not NR.layer then
    local byVar = NR.idx.areaNPCs[wid]
    local npcs = byVar and byVar[variant]
    if npcs then
      local sel = NR.selectedRecipe
      local selSet = sel and NR.idx.recipeNPCs[sel]
      for _, nid in ipairs(npcs) do
        local spot = NR:GetSpot(nid, wid, variant)
        if spot then
          local isSel = (selSet and selSet[nid]) and true or false
          if NR.focus and NR.focus.npcID == nid then
            -- wskazany w zakładce „Nauka": ma własny pin niżej
          elseif mode == "all" or isSel then
            tinsert(show, { nid = nid, spot = spot, sel = isSel })
          end
        end
      end
    end
  end

  local focus = NR.focus
  if focus and wid and not NR.layer and focus.spot.a == wid and (focus.spot.v or 0) == (variant or 0) then
    tinsert(show, { nid = focus.npcID, spot = focus.spot, sel = true, focus = focus })
  end

  local w, h = WorldMapButton:GetWidth(), WorldMapButton:GetHeight()
  if not w or not h or w <= 0 or h <= 0 then
    w, h = 1002, 668
  end

  for i = 1, #show do
    local e = show[i]
    local p = GetPin(i)
    p.npcID, p.focus = e.nid, e.focus
    p.spot = e.spot
    p.areaID = wid
    p.variant = variant
    -- wyróżniony pin powiększamy rozmiarem, nie SetScale: skala ramki mnoży też
    -- przesunięcie kotwicy, więc pin lądował 25% dalej od rogu mapy
    local size = e.sel and PIN_SIZE * 1.25 or PIN_SIZE
    p:SetWidth(size)
    p:SetHeight(size)
    p:ClearAllPoints()
    p:SetPoint("CENTER", WorldMapButton, "TOPLEFT",
      e.spot.x / 100 * w, -e.spot.y / 100 * h)
    p.icon:SetTexture(e.focus and NR.Train:Icon(e.focus.e) or NR:GetNPCIcon(e.nid))
    local cr, cg, cb = NR:GetNPCColor(e.nid)
    if e.focus then cr, cg, cb = 0.25, 0.9, 0.25 end
    p.bg:SetTexture(cr, cg, cb, 0.95)
    -- strefa przybliżona (punkt leży w nakładającym się prostokącie albo na
    -- granicy strefy): pin jest półprzezroczysty, żeby nie sugerować pewności
    p:SetAlpha(e.spot.z and 0.6 or 1)
    if e.sel then
      p.hl:Show()
    else
      p.hl:Hide()
    end
    p:Show()
  end
  for i = #show + 1, #pins do
    if pins[i] then pins[i]:Hide() end
  end

  self:UpdateModeButton()
end

-- Piny zakładki „Zbieranie": osobna pula, mniejsze, w kolorze szansy na punkt.
local GPIN_SIZE, GPIN_LIMIT = 14, 350
local gpins = {}

local function GetGatherPin(i)
  local p = gpins[i]
  if p then return p end
  p = CreateFrame("Button", nil, WorldMapButton)
  p:SetWidth(GPIN_SIZE)
  p:SetHeight(GPIN_SIZE)
  p:SetFrameLevel(WorldMapButton:GetFrameLevel() + 5)
  p:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  p.bg = p:CreateTexture(nil, "BACKGROUND")
  p.bg:SetAllPoints()
  p.icon = p:CreateTexture(nil, "ARTWORK")
  p.icon:SetPoint("TOPLEFT", 2, -2)
  p.icon:SetPoint("BOTTOMRIGHT", -2, 2)
  p.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  p:SetScript("OnEnter", function(self) Map:GatherPinOnEnter(self) end)
  p:SetScript("OnLeave", function()
    local tip = NR:GetTip()
    if tip then tip:Hide() end
  end)
  p:SetScript("OnClick", function(self, button)
    if button == "RightButton" then
      NR.Gather:ClearLayer()
    elseif NR.GUI then
      NR.GUI:ShowGather(self.data.l.e.cat, self.data.l.e.key)
    end
  end)
  gpins[i] = p
  return p
end

function Map:UpdateGatherPins(wid, variant)
  local w, h = WorldMapButton:GetWidth(), WorldMapButton:GetHeight()
  if not w or not h or w <= 0 or h <= 0 then w, h = 1002, 668 end
  -- mapa odświeża się często, a pinów są setki: rysujemy tylko po zmianie
  local first = NR.layer and NR.layer.list[1]
  local rank = first and NR.Gather:Skill(first.e.cat)
  local key = table.concat({ NR.layer and NR.layer.id or 0, wid or 0, variant or 0, w, h, rank or 0 }, ":")
  if key == self.gatherKey then return end
  self.gatherKey = key

  local list, total = {}, 0
  -- punkty są tylko dla map stref, nie dla pięter
  if NR.layer and wid and (variant or 0) == 0 then
    list, total = NR.Gather:Pins(NR.layer, wid, GPIN_LIMIT)
  end
  self.gatherCount = total
  for i, d in ipairs(list) do
    local p = GetGatherPin(i)
    p.data, p.areaID = d, wid
    p:ClearAllPoints()
    p:SetPoint("CENTER", WorldMapButton, "TOPLEFT", d.x / 100 * w, -d.y / 100 * h)
    local src = d.l.src
    p.icon:SetTexture(src.i and not d.l.e.b and NR:GetItemIcon(src.i[1]) or NR.Gather:Icon(d.l.e))
    p.bg:SetTexture(d.color[1], d.color[2], d.color[3], 1)
    p:Show()
  end
  for i = #list + 1, #gpins do gpins[i]:Hide() end
end

function Map:GatherPinOnEnter(pin)
  local tip = NR:GetTip()
  if not tip or not pin.data then return end
  tip:SetOwner(pin, "ANCHOR_RIGHT")
  tip:ClearLines()
  NR.Gather:PinTip(tip, pin)
  tip:AddLine(format("%s   X: %.1f   Y: %.1f", NR:GetZoneName(pin.areaID), pin.data.x, pin.data.y), 0.6, 1, 0.6)
  local dist, dir = NR:DistanceTo(pin.areaID, 0, pin.data.x, pin.data.y)
  if dist and dir then tip:AddLine(format(NR:T("direction_fmt"), dir, dist), 1, 0.9, 0.5) end
  tip:AddLine(" ")
  tip:AddLine(NR:T("ga_pin_click"), 0.5, 0.8, 1)
  tip:Show()
end

function Map:PinOnEnter(pin)
  local tip = NR:GetTip()
  if not tip then return end
  local nid = pin.npcID
  if pin.focus then
    tip:SetOwner(pin, "ANCHOR_RIGHT")
    tip:ClearLines()
    NR.Train:FocusTip(tip, pin.focus)
    tip:AddLine(format("%s   X: %.1f   Y: %.1f", NR:GetZoneName(pin.areaID), pin.spot.x, pin.spot.y), 0.6, 1, 0.6)
    local dist, dir = NR:DistanceTo(pin.areaID, pin.variant, pin.spot.x, pin.spot.y)
    if dist and dir then tip:AddLine(format(NR:T("direction_fmt"), dir, dist), 1, 0.9, 0.5) end
    tip:AddLine(" ")
    tip:AddLine(NR:T("tr_pin_click"), 0.5, 0.8, 1)
    tip:Show()
    return
  end
  local n = D.N[nid]
  if not n then return end

  tip:SetOwner(pin, "ANCHOR_RIGHT")
  tip:ClearLines()
  tip:AddLine(NR:Plain(n.n or ("NPC #" .. nid)), 1, 0.82, 0)
  if n.s and n.s ~= "" then
    tip:AddLine(NR:Plain(n.s), 0.75, 0.75, 0.75)
  end
  if n.f and n.f ~= "" then
    tip:AddLine(NR:T("faction") .. " " .. NR:Plain(n.f), 0.6, 0.8, 1)
  end

  local spot = pin.spot
  if spot then
    tip:AddLine(format("%s   X: %.1f   Y: %.1f",
      NR:GetZoneName(pin.areaID), spot.x, spot.y), 0.6, 1, 0.6)
    local dist, dir = NR:DistanceTo(pin.areaID, pin.variant, spot.x, spot.y)
    if dist and dir then
      tip:AddLine(format(NR:T("direction_fmt"), dir, dist), 1, 0.9, 0.5)
    end
    if spot.u then
      tip:AddLine(NR:T("uncertain"), 1, 0.6, 0.3)
    end
    if spot.z then
      tip:AddLine(NR:T("uncertain_zone"), 1, 0.6, 0.3)
    end
  end

  local list = NR.idx.npcRecipes[nid]
  if list and #list > 0 then
    tip:AddLine(" ")
    tip:AddLine(format(NR:T("pin_recipes"), #list), 1, 0.82, 0)
    local maxShow = 12
    for i = 1, math.min(#list, maxShow) do
      local sid = list[i]
      local cr, cg, cb = NR:QualityColor(NR:GetRecipeQuality(sid))
      local suffix = ""
      if NR:IsKnown(sid) then
        suffix = "  |cff40ff40" .. NR:T("known") .. "|r"
      end
      tip:AddLine(NR:GetRecipeName(sid) .. suffix, cr, cg, cb)
    end
    if #list > maxShow then
      tip:AddLine(format(NR:T("and_more"), #list - maxShow), 0.7, 0.7, 0.7)
    end
  end

  tip:AddLine(" ")
  tip:AddLine(NR:T("pin_click"), 0.5, 0.8, 1)
  tip:Show()
end

function Map:PinOnClick(pin, button)
  if pin.focus then
    if button == "RightButton" then
      NR.Train:ClearFocus()
    elseif NR.GUI then
      NR.GUI:ShowPanel("train", pin.focus.e.cat, pin.focus.e.key)
    end
    return
  end
  if button == "RightButton" then
    NR.db.mapMode = "all"
    self:Update()
  elseif NR.GUI then
    NR.GUI:ShowNPC(pin.npcID)
  end
end

-- ---------------------------------------------------------------------------
-- współrzędne gracza i kursora
-- ---------------------------------------------------------------------------

function Map:CreateCoords()
  local f = CreateFrame("Frame", "NavigatorRecCoords", WorldMapButton)
  f:SetWidth(420)
  f:SetHeight(22)
  f:SetPoint("BOTTOM", WorldMapButton, "BOTTOM", 0, 8)
  f:SetFrameLevel(WorldMapButton:GetFrameLevel() + 8)
  local bg = f:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  bg:SetTexture(0, 0, 0, 0.65)
  f.text = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  f.text:SetPoint("CENTER", 0, 0)
  f.text:SetTextColor(1, 1, 1)
  f:Hide()
  self.coords = f
end

function Map:CursorOnMap()
  if not (GetCursorPosition and WorldMapButton) then return nil end
  local mx, my = GetCursorPosition()
  if not mx or not my then return nil end
  local scale = WorldMapButton:GetEffectiveScale()
  local left, top = WorldMapButton:GetLeft(), WorldMapButton:GetTop()
  local w, h = WorldMapButton:GetWidth(), WorldMapButton:GetHeight()
  if not (left and top and w and h and scale and scale > 0) then return nil end
  local x = (mx / scale - left) / w
  local y = (top - my / scale) / h
  if x < 0 or x > 1 or y < 0 or y > 1 then return nil end
  return x, y
end

function Map:UpdateCoords()
  local f = self.coords
  if not f then return end
  if not (NR.db and NR.db.showCoords) then
    f:Hide()
    return
  end
  local parts = {}
  local px, py
  if GetPlayerMapPosition then px, py = GetPlayerMapPosition("player") end
  if px and py and not (px == 0 and py == 0) then
    tinsert(parts, format(NR:T("coords_player"), px * 100, py * 100))
  else
    tinsert(parts, NR:T("coords_no_player"))
  end
  local cx, cy = self:CursorOnMap()
  if cx and cy then
    tinsert(parts, format(NR:T("coords_cursor"), cx * 100, cy * 100))
  end
  if self.currentAreaID then
    tinsert(parts, format(NR:T("coords_zone"), NR:GetZoneName(self.currentAreaID)))
  end
  local text = table.concat(parts, "   |   ")
  f.text:SetText(text)
  local w = f.text:GetStringWidth() or 0
  f:SetWidth(math.max(160, w + 20))
  f:Show()
end

-- ---------------------------------------------------------------------------
-- przycisk trybu pinów
-- ---------------------------------------------------------------------------

function Map:CreateModeButton()
  local b = CreateFrame("Button", "NavigatorRecMapMode", WorldMapButton)
  b:SetWidth(170)
  b:SetHeight(22)
  b:SetPoint("BOTTOMRIGHT", WorldMapButton, "BOTTOMRIGHT", -8, 8)
  b:SetFrameLevel(WorldMapButton:GetFrameLevel() + 8)
  b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  local bg = b:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  bg:SetTexture(0.1, 0.1, 0.14, 0.8)
  b.label = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  b.label:SetPoint("CENTER", 0, 0)
  b:SetScript("OnClick", function(self, button)
    if button == "RightButton" then
      if NR.GUI then NR.GUI:Toggle() end
    else
      Map:CycleMode()
    end
  end)
  b:SetScript("OnEnter", function(self)
    local tip = NR:GetTip()
    if not tip then return end
    tip:SetOwner(self, "ANCHOR_TOP")
    tip:ClearLines()
    tip:AddLine("NavigatorRec", 0.2, 1, 0.6)
    tip:AddLine(NR:T("map_mode_hint"), 1, 1, 1)
    tip:Show()
  end)
  b:SetScript("OnLeave", function()
    local tip = NR:GetTip()
    if tip then tip:Hide() end
  end)
  self.modeBtn = b
  self:UpdateModeButton()
end

-- Drugi przycisk, nad trybem pinów: warstwa zbierania.
function Map:CreateGatherButton()
  local b = CreateFrame("Button", "NavigatorRecMapGather", WorldMapButton)
  b:SetWidth(170)
  b:SetHeight(22)
  b:SetPoint("BOTTOMRIGHT", self.modeBtn, "TOPRIGHT", 0, 4)
  b:SetFrameLevel(WorldMapButton:GetFrameLevel() + 8)
  b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  local bg = b:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  bg:SetTexture(0.1, 0.1, 0.14, 0.8)
  b.label = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  b.label:SetPoint("CENTER", 0, 0)
  b:SetScript("OnClick", function(_, button)
    if button == "RightButton" then
      NR.Gather:ClearLayer()
    else
      NR.Gather:CycleLayer()
    end
  end)
  b:SetScript("OnEnter", function(self)
    local tip = NR:GetTip()
    if not tip then return end
    tip:SetOwner(self, "ANCHOR_TOP")
    tip:ClearLines()
    tip:AddLine("NavigatorRec", 0.2, 1, 0.6)
    tip:AddLine(NR:T("ga_map_hint"), 1, 1, 1)
    tip:Show()
  end)
  b:SetScript("OnLeave", function()
    local tip = NR:GetTip()
    if tip then tip:Hide() end
  end)
  self.gatherBtn = b
  self:UpdateGatherButton()
end

function Map:UpdateGatherButton()
  local b = self.gatherBtn
  if not b then return end
  if NR.layer then
    b.label:SetText(NR:T("ga_map_on", NR:Truncate(NR.layer.title, 30), self.gatherCount or 0))
  else
    b.label:SetText(NR:T("ga_map_off"))
  end
  b:SetWidth(math.max(120, (b.label:GetStringWidth() or 0) + 18))
end

function Map:CycleMode()
  local order = { "all", "sel", "off" }
  local cur = (NR.db and NR.db.mapMode) or "all"
  local i = 1
  for k, v in ipairs(order) do
    if v == cur then i = k end
  end
  NR.db.mapMode = order[(i % #order) + 1]
  self:UpdateModeButton()
  self:Update()
end

function Map:UpdateModeButton()
  local b = self.modeBtn
  if not b then return end
  local mode = (NR.db and NR.db.mapMode) or "all"
  local txt
  if mode == "sel" then
    txt = NR:T("pins_sel")
  elseif mode == "off" then
    txt = NR:T("pins_off")
  else
    txt = NR:T("pins_all")
  end
  if mode == "sel" and NR.selectedRecipe then
    txt = txt .. " (" .. NR:Truncate(NR:GetRecipeName(NR.selectedRecipe), 22) .. ")"
  end
  b.label:SetText(txt)
  local w = b.label:GetStringWidth() or 0
  b:SetWidth(math.max(120, w + 18))
end

-- ---------------------------------------------------------------------------
-- nawigacja: pokaż obszar (i piętro) na mapie świata
-- ---------------------------------------------------------------------------

function Map:ShowArea(wid, variant, sid)
  if not wid or not WorldMapFrame then return end
  local area = D.A[wid]
  if not area then return end
  if sid then NR.selectedRecipe = sid end
  if NR.db and NR.db.mapMode == "off" then NR.db.mapMode = "sel" end

  if not WorldMapFrame:IsShown() then
    if ToggleFrame then
      ToggleFrame(WorldMapFrame)
    else
      WorldMapFrame:Show()
    end
  end

  local function apply()
    if area.a ~= 0 and SetMapByID then
      pcall(SetMapByID, wid)
    end
    -- z mapą terenu poziom 1 to teren, a piętra zaczynają się od 2
    local level = (variant or 0) + ((DungeonUsesTerrainMap and DungeonUsesTerrainMap()) and 1 or 0)
    if level > 0 and SetDungeonMapLevel then
      pcall(SetDungeonMapLevel, level)
    end
    Map:Update()
  end

  apply()
  NR:After(0.15, apply)
  NR:After(0.5, apply)
end

function Map:UpdateLocale()
  self:UpdateModeButton()
  self:UpdateGatherButton()
  self:UpdateCoords()
end

-- ---------------------------------------------------------------------------
-- start
-- ---------------------------------------------------------------------------

function Map:Init()
  if self.inited then return end
  if not (WorldMapFrame and WorldMapButton) then return end
  self.inited = true

  NR:HookGlobal("WorldMapFrame_Update", function() Map:Update() end)
  NR:HookGlobal("WorldMapFrame_OnShow", function() Map:Update() end)

  local upd = CreateFrame("Frame", "NavigatorRecMapUpdater", WorldMapFrame)
  upd:SetWidth(1)
  upd:SetHeight(1)
  upd:SetPoint("TOPLEFT", WorldMapFrame, "TOPLEFT")
  upd.elapsed = 0
  upd:SetScript("OnUpdate", function(self, elapsed)
    self.elapsed = self.elapsed + (elapsed or 0)
    if self.elapsed < 0.1 then return end
    self.elapsed = 0
    if WorldMapFrame:IsShown() then
      Map:UpdateCoords()
    end
  end)

  self:CreateCoords()
  self:CreateModeButton()
  self:CreateGatherButton()
  self:Update()
end
