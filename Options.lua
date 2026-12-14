-- Esc > Options > AddOns > Auction House Assistant (user, 2026-12-08: it
-- was missing from the list): whether Auctionator is there, what this addon
-- gives and where, and a button for the market window.
local _, ns = ...
if ns.off then return end -- the old addon is on (Guard.lua)

local function Make()
	local f = CreateFrame("Frame")
	f:Hide()
	local head = f:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
	head:SetPoint("TOPLEFT", 16, -16)
	head:SetText("Auction House Assistant")

	local ah = f:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	ah:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -14)

	local what = f:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	what:SetPoint("TOPLEFT", ah, "BOTTOMLEFT", 0, -16)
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
		local IsLoaded = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
		local on = IsLoaded and IsLoaded("Auctionator")
		ah:SetText("Auctionator: " .. (on and "|cff66ff66on|r, market moves work"
			or "|cffff6060off|r, market moves need it"))
		open:SetEnabled(on and true or false)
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
