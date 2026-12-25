-- NavigatorRec — przycisk na minimapie.
local addonName, ns = ...
local NR = ns

local Mini = {}
NR.Minimap = Mini

local DEFAULT_ANGLE = 200
-- wersja ustawień przycisku: po aktualizacji dodatku przycisk jest pokazywany
-- ponownie, nawet jeśli starsza wersja zapisała jego ukrycie
local SETTINGS_VERSION = 2

local STRATA_ORDER = {
  BACKGROUND = 1, LOW = 2, MEDIUM = 3, HIGH = 4,
  DIALOG = 5, FULLSCREEN = 6, TOOLTIP = 7,
}

local function UpdatePosition(self)
  local ang = (NR.db and NR.db.minimap and NR.db.minimap.angle) or DEFAULT_ANGLE
  local rad = ang * math.pi / 180
  local r = 82
  self:ClearAllPoints()
  self:SetPoint("CENTER", Minimap, "CENTER", math.cos(rad) * r, math.sin(rad) * r)
end

-- Poziom i strata liczone względem samej minimapy. Inne dodatki potrafią
-- podnieść minimapę (SetFrameStrata / SetFrameLevel) — przycisk z wpisanym na
-- sztywno poziomem 8 i strata MEDIUM znikał wtedy POD mapą i wyglądał na brak
-- ikony. Nie schodzimy nigdy poniżej MEDIUM.
local function SyncLayer(b)
  if not (Minimap and b) then return end

  local lvl = 0
  if Minimap.GetFrameLevel then
    local ok, v = pcall(Minimap.GetFrameLevel, Minimap)
    if ok and type(v) == "number" then lvl = v end
  end
  b:SetFrameLevel(lvl + 2)

  local strata = "MEDIUM"
  if Minimap.GetFrameStrata then
    local ok, s = pcall(Minimap.GetFrameStrata, Minimap)
    if ok and type(s) == "string" and STRATA_ORDER[s]
      and STRATA_ORDER[s] > STRATA_ORDER[strata] then
      strata = s
    end
  end
  b:SetFrameStrata(strata)
end

local function SyncLater()
  local b = Mini.button
  if b and b.IsShown and b:IsShown() then SyncLayer(b) end
end

function Mini:Init()
  if self.inited then return end
  if not Minimap then
    -- minimapa bywa gotowa dopiero chwilę po załadowaniu interfejsu
    if NR.After then
      NR:After(2, function() Mini:Init() end)
      NR:After(8, function() Mini:Init() end)
    end
    return
  end
  self.inited = true

  local db = NR.db or {}
  db.minimap = db.minimap or {}
  if db.minimap.version ~= SETTINGS_VERSION then
    -- starsza wersja mogła zapisać ukrycie przycisku (albo ustawienia z czasu,
    -- gdy przycisk w ogóle się nie pojawiał) — pokazujemy go ponownie, raz
    db.minimap.hide = false
    db.minimap.version = SETTINGS_VERSION
  end

  local b = CreateFrame("Button", "NavigatorRecMinimapButton", Minimap)
  b:SetWidth(31)
  b:SetHeight(31)
  b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  b:RegisterForDrag("LeftButton")
  b:SetMovable(true)
  SyncLayer(b)

  b.icon = b:CreateTexture(nil, "BACKGROUND")
  b.icon:SetWidth(20)
  b.icon:SetHeight(20)
  b.icon:SetPoint("TOPLEFT", 7, -6)
  b.icon:SetTexture("Interface\\Icons\\INV_Misc_Map_01")
  b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)

  b.border = b:CreateTexture(nil, "OVERLAY")
  b.border:SetWidth(53)
  b.border:SetHeight(53)
  b.border:SetPoint("TOPLEFT")
  b.border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")

  b:SetScript("OnClick", function(self, button)
    if button == "RightButton" then
      if NR.db and NR.db.minimap then NR.db.minimap.hide = true end
      self:Hide()
      NR:Print(NR:T("msg_minimap_hidden"))
    elseif NR.GUI then
      NR.GUI:Toggle()
    end
  end)
  b:SetScript("OnDragStart", function(self) self:StartMoving() end)
  b:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    if GetCursorPosition and Minimap.GetCenter then
      local mx, my = GetCursorPosition()
      local scale = Minimap:GetEffectiveScale()
      local cx, cy = Minimap:GetCenter()
      if mx and my and scale and scale > 0 and cx and cy then
        local dx = mx / scale - cx
        local dy = my / scale - cy
        local ang
        if math.atan2 then
          ang = math.atan2(dy, dx)
        else
          ang = math.atan(dy, dx)
        end
        if NR.db and NR.db.minimap then
          NR.db.minimap.angle = ang * 180 / math.pi
        end
      end
    end
    UpdatePosition(self)
  end)
  b:SetScript("OnEnter", function(self)
    local tip = NR:GetTip()
    if not tip then return end
    tip:SetOwner(self, "ANCHOR_LEFT")
    tip:ClearLines()
    tip:AddLine("NavigatorRec", 0.2, 1, 0.6)
    tip:AddLine(NR:T("minimap_hint"), 1, 1, 1)
    tip:Show()
  end)
  b:SetScript("OnLeave", function()
    local tip = NR:GetTip()
    if tip then tip:Hide() end
  end)
  -- inne dodatki mogą podnieść minimapę już po naszej inicjalizacji
  b:SetScript("OnShow", function(self) SyncLayer(self) end)

  self.button = b
  UpdatePosition(b)
  if db.minimap.hide then
    b:Hide()
    NR:Print(NR:T("msg_minimap_hidden_state"))
  else
    b:Show()
  end

  -- minimapa bywa przesuwana albo podnoszona przez inne dodatki po załadowaniu
  if NR.After then
    NR:After(3, SyncLater)
    NR:After(10, SyncLater)
  end
end

function Mini:Toggle()
  if not (NR.db and NR.db.minimap) then return end
  if not self.button then
    self:Init()
    if not self.button then return end
  end
  if NR.db.minimap.hide then
    NR.db.minimap.hide = false
    SyncLayer(self.button)
    UpdatePosition(self.button)
    self.button:Show()
    NR:Print(NR:T("msg_minimap_shown"))
  else
    NR.db.minimap.hide = true
    self.button:Hide()
    NR:Print(NR:T("msg_minimap_hidden"))
  end
end
