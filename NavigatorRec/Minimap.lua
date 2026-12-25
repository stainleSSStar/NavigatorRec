-- NavigatorRec — przycisk na minimapie.
local addonName, ns = ...
local NR = ns

local Mini = {}
NR.Minimap = Mini

local DEFAULT_ANGLE = 200

local function UpdatePosition(self)
  local ang = (NR.db and NR.db.minimap and NR.db.minimap.angle) or DEFAULT_ANGLE
  local rad = ang * math.pi / 180
  local r = 82
  self:ClearAllPoints()
  self:SetPoint("CENTER", Minimap, "CENTER", math.cos(rad) * r, math.sin(rad) * r)
end

function Mini:Init()
  if self.inited then return end
  if not Minimap then return end
  self.inited = true

  local b = CreateFrame("Button", "NavigatorRecMinimapButton", Minimap)
  b:SetWidth(31)
  b:SetHeight(31)
  b:SetFrameStrata("MEDIUM")
  b:SetFrameLevel(8)
  b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  b:RegisterForDrag("LeftButton")
  b:SetMovable(true)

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
      NR.db.minimap.hide = true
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
        NR.db.minimap.angle = ang * 180 / math.pi
      end
    end
    UpdatePosition(self)
  end)
  b:SetScript("OnEnter", function(self)
    if not GameTooltip then return end
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:ClearLines()
    GameTooltip:AddLine("NavigatorRec", 0.2, 1, 0.6)
    GameTooltip:AddLine(NR:T("minimap_hint"), 1, 1, 1)
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function()
    if GameTooltip then GameTooltip:Hide() end
  end)

  self.button = b
  if NR.db.minimap and NR.db.minimap.hide then b:Hide() end
  UpdatePosition(b)
end

function Mini:Toggle()
  if not self.button then return end
  local hidden = NR.db.minimap and NR.db.minimap.hide
  if hidden then
    NR.db.minimap.hide = false
    self.button:Show()
    UpdatePosition(self.button)
    NR:Print(NR:T("msg_minimap_shown"))
  else
    NR.db.minimap.hide = true
    self.button:Hide()
    NR:Print(NR:T("msg_minimap_hidden"))
  end
end
