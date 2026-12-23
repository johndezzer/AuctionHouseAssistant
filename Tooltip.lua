-- Item tooltips: no block of ours (user, 2026-12-12: the price table was laid
-- out after Miruz0's Auction assistant; "remove the whole block"). The
-- "Auction" line Auctionator draws shows our price (user, 2026-12-21).
local _, ns = ...
if ns.off then return end -- the old addon is on (Guard.lua)
-- Run once the saved settings are read, not at all while turned off (Guard.lua).
ns.Run(function()

local function Report(step, err)
	if AuctionHouseAssistant_ReportError then AuctionHouseAssistant_ReportError(step, err) end
end

-- Auctionator's price lines (Auction, Vendor) were turned off once a character
-- while our table showed the price: on again, once, for those characters.
local function RestoreAuctionator()
	local C = Auctionator and Auctionator.Config
	if not (C and C.Set and C.Options and C.Options.AUCTION_TOOLTIPS) then return end
	local g = AuctionHouseAssistantGlobal
	if type(g) ~= "table" or type(g.auctionatorMuted) ~= "table" then return end
	local who = (UnitName("player") or "?") .. "-" .. (GetRealmName() or "?")
	if not g.auctionatorMuted[who] then return end
	g.auctionatorMuted[who] = nil
	for _, k in ipairs({ "AUCTION_TOOLTIPS", "VENDOR_TOOLTIPS" }) do
		if C.Options[k] then C.Set(C.Options[k], true) end
	end
	if DEFAULT_CHAT_FRAME then
		DEFAULT_CHAT_FRAME:AddMessage("|cffffd100Auction House Assistant:|r Auctionator's price lines in item tooltips are on again.")
	end
end

-- Auctionator's "Auction" line: our price instead of its scan's (user,
-- 2026-12-21: "our median minus one copper from the last scan", no other
-- prices), AuctionHouseAssistant_Price; none: no line. Its mean and age of
-- that price go too. Its Vendor line stays.
local function OurAuctionLine()
	local T = Auctionator and Auctionator.Tooltip
	if not (T and T.ShowTipWithPricingDBKey and T.AddAuctionTip) or T.ahaPrice then return end
	T.ahaPrice = true
	local link, count
	local show = T.ShowTipWithPricingDBKey
	T.ShowTipWithPricingDBKey = function(tip, keys, itemLink, itemCount, ...)
		link, count = itemLink, itemCount
		local ok, err = pcall(show, tip, keys, itemLink, itemCount, ...)
		link, count = nil, nil
		if not ok then error(err, 0) end
	end
	T.AddAuctionTip = function(tip, _, countString, cannotAuction)
		if cannotAuction or not (link and AuctionHouseAssistant_Price) then return end
		local ok, one = pcall(AuctionHouseAssistant_Price, nil, link)
		if not (ok and type(one) == "number") then return end
		countString = countString or ""
		local price = one * ((countString ~= "" and count) or 1)
		local money = Auctionator.Utilities and Auctionator.Utilities.CreatePaddedMoneyString
		tip:AddDoubleLine((Auctionator.Locales and Auctionator.Locales.Apply and Auctionator.Locales.Apply("AUCTION")
			or "Auction") .. countString,
			WHITE_FONT_COLOR:WrapTextInColorCode(money and money(price) or GetMoneyString(price)))
	end
	if T.AddAuctionMeanTip then T.AddAuctionMeanTip = function() end end
	if T.AddAuctionAgeTip then T.AddAuctionAgeTip = function() end end
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:SetScript("OnEvent", function()
	local ok, err = pcall(RestoreAuctionator)
	if not ok then Report("Auctionator tooltips", err) end
	ok, err = pcall(OurAuctionLine)
	if not ok then Report("Auction tooltip line", err) end
end)

end)
