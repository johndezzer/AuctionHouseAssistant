-- The round minimap button, as Quest Assistant has it (its ZoneQuests.lua).
local _, ns = ...
if ns.off then return end -- the old addon is on (Guard.lua)
-- Run once the saved settings are read, not at all while turned off (Guard.lua).
ns.Run(function()

-- A round button on the minimap's edge (LibDBIcon's when there, else our
-- own, draggable). o: key (the LibDataBroker name), global (our own
-- button's name), icon, title, hint (its tooltip's second line), onClick,
-- db (where its place is kept), pos (its first place, in degrees).
local function MinimapButton(o)
	local db = o.db
	db.minimapPos = db.minimapPos or o.pos
	local LS = _G.LibStub
	local ldb = LS and LS("LibDataBroker-1.1", true)
	local dbi = LS and LS("LibDBIcon-1.0", true)
	if ldb and dbi then
		local obj = ldb:GetDataObjectByName(o.key) or ldb:NewDataObject(o.key, {
			type = "launcher",
			icon = o.icon,
			label = o.title,
			OnClick = function() o.onClick() end,
			OnTooltipShow = function(tt)
				tt:AddLine(o.title)
				tt:AddLine(o.hint, 1, 1, 1)
			end,
		})
		if obj and not dbi:IsRegistered(o.key) then dbi:Register(o.key, obj, db) end
		return
	end
	-- No LibDBIcon: a plain round button on the minimap's edge, draggable.
	local b = CreateFrame("Button", o.global, Minimap)
	b:SetSize(31, 31)
	b:SetFrameStrata("MEDIUM")
	b:SetFrameLevel(8)
	b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
	local bg = b:CreateTexture(nil, "BACKGROUND")
	bg:SetSize(20, 20)
	bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
	bg:SetPoint("TOPLEFT", 7, -5)
	local icon = b:CreateTexture(nil, "ARTWORK")
	icon:SetSize(17, 17)
	icon:SetTexture(o.icon)
	icon:SetPoint("TOPLEFT", 7, -6)
	local ring = b:CreateTexture(nil, "OVERLAY")
	ring:SetSize(53, 53)
	ring:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
	ring:SetPoint("TOPLEFT")
	local function Place()
		local a = math.rad(db.minimapPos or o.pos)
		local r = (Minimap:GetWidth() / 2) + 5
		b:ClearAllPoints()
		b:SetPoint("CENTER", Minimap, "CENTER", math.cos(a) * r, math.sin(a) * r)
	end
	b:RegisterForDrag("LeftButton")
	b:SetScript("OnDragStart", function(self)
		self:SetScript("OnUpdate", function()
			local mx, my = Minimap:GetCenter()
			local cx, cy = GetCursorPosition()
			local s = Minimap:GetEffectiveScale()
			db.minimapPos = math.deg(math.atan2(cy / s - my, cx / s - mx)) % 360
			Place()
		end)
	end)
	b:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
	b:SetScript("OnClick", function() o.onClick() end)
	b:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		GameTooltip:AddLine(o.title)
		GameTooltip:AddLine(o.hint, 1, 1, 1)
		GameTooltip:Show()
	end)
	b:SetScript("OnLeave", function() GameTooltip:Hide() end)
	Place()
end

ns.MinimapButton = MinimapButton

end)
