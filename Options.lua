-- Esc > Options > AddOns > Auction House Assistant (user, 2026-12-08: it
-- was missing from the list): the addon on or off, whether Auctionator is
-- there, what this addon gives and where, and a button for the market window.
-- Made also while the addon is turned off: it is turned on again here.
local _, ns = ...
if ns.off then return end -- the old addon is on (Guard.lua)

-- The addons this one needs, at the top right across from its name: a heading,
-- then a line for each, "* name  status". The same words, look and code in all
-- of John Dezzer's addons (user, 2026-12-24). right: where the longest line
-- ends. Returns what looks at the states anew, true if all are on; an entry's
-- ready() can say that a loaded addon is still turned off.
local function NeededList(f, right, addons)
	local box = CreateFrame("Frame", nil, f)
	box:SetPoint("TOPRIGHT", f, "TOPLEFT", right, -18)
	box:SetSize(200, 12 + #addons * 18)
	local head = box:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	head:SetPoint("TOPLEFT")
	head:SetText("Requires next addons:")
	local rows = {}
	for i in ipairs(addons) do
		rows[i] = box:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
		rows[i]:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -6 - (i - 1) * 18)
	end
	return function()
		local loaded = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
		local info = (C_AddOns and C_AddOns.GetAddOnInfo) or GetAddOnInfo
		local width, all = head:GetStringWidth(), true
		for i, a in ipairs(addons) do
			local state = "|cff4dff4dinstalled and on|r"
			if not (loaded and loaded(a.addon) and (not a.ready or a.ready())) then
				all = false
				local reason = info and select(6, pcall(info, a.addon))   -- pcall's own, then the 5th
				state = reason == "MISSING" and "|cffff4d4dnot installed|r" or "|cffff4d4dinstalled, but turned off|r"
			end
			rows[i]:SetText("\226\128\162 " .. (a.title or a.addon) .. "  " .. state)
			width = math.max(width, rows[i]:GetStringWidth())
		end
		box:SetWidth(width)
		return all
	end
end

local function Make()
	local f = CreateFrame("Frame")
	f:Hide()
	local head = f:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
	head:SetPoint("TOPLEFT", 16, -16)
	head:SetText("Auction House Assistant")

	-- Smaller than the name, tick and words (user, 2026-12-24); the same head
	-- in all of John Dezzer's addons.
	local power = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
	power:SetSize(20, 20)
	power:SetPoint("LEFT", head, "RIGHT", 10, 0)
	local plabel = f:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	plabel:SetPoint("LEFT", power, "RIGHT", 1, 0)
	local function ShowPower(on)
		power:SetChecked(on)
		plabel:SetText(on and "The addon is |cff66ff66on|r" or "The addon is |cffff6060off|r")
	end
	power:SetScript("OnClick", function(self) ns.SetTurnedOff(not self:GetChecked()) end)
	power:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:AddLine("Reloads the interface.", 1, 1, 1)
		GameTooltip:Show()
	end)
	power:SetScript("OnLeave", function() GameTooltip:Hide() end)

	local ShowNeeded = NeededList(f, 616, { { addon = "Auctionator" } })

	local what = f:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	what:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -30)
	what:SetWidth(560)
	what:SetJustifyH("LEFT")
	what:SetSpacing(4)
	what:SetText(
		"|cffffd200At the auction house, Sell tab:|r how many are on sale, the lowest and the median, the listings"
		.. " like yours first, the price put in your way, a chart of the item's past prices.\n"
		.. "|cffffd200Market moves|r (/market, or the coins button at the minimap): items whose price and supply"
		.. " moved, from Auctionator's full scans.")

	local open = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
	open:SetSize(160, 22)
	open:SetPoint("TOPLEFT", what, "BOTTOMLEFT", 0, -16)
	open:SetText("Open Market moves")
	open:SetScript("OnClick", function()
		local cmd = SlashCmdList and SlashCmdList.JDAAMARKET
		if cmd then pcall(cmd, "") end
	end)

	f:SetScript("OnShow", function()
		local on = not ns.TurnedOff()
		ShowPower(on)
		open:SetEnabled(ShowNeeded() and on)
	end)

	if Settings and Settings.RegisterCanvasLayoutCategory then
		local cat = Settings.RegisterCanvasLayoutCategory(f, "Auction House Assistant")
		Settings.RegisterAddOnCategory(cat)
	elseif InterfaceOptions_AddCategory then
		f.name = "Auction House Assistant"
		InterfaceOptions_AddCategory(f)
	end
end

local ok, err = pcall(Make)
if not ok and AuctionHouseAssistant_ReportError then AuctionHouseAssistant_ReportError("Options", err) end
