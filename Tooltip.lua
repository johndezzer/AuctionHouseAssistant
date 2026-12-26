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

-- A reagent in the profession window, or a reagent or recipe in Professions
-- Assistant's: you buy it, not sell it (user, 2026-12-26). Known by the
-- frames the tooltip hangs on. Not what the recipe makes.
local function Buying(tip, link)
	local info = tip.info or tip.processingInfo
	if type(info) == "table" and info.getterName == "GetRecipeResultItem" then return false end
	local frame = tip.GetOwner and tip:GetOwner()
	for _ = 1, 12 do
		if not frame then return false end
		local name = frame.GetName and frame:GetName()
		if type(name) == "string" then
			if name:find("^Profession") or name:find("^TradeSkill") or name:find("^Craft") then return true end
			if name:find("^RecipeAssistant") then
				local id = tonumber(link:match("item:(%d+)"))
				if type(RecipeAssistantReagents) == "table" and RecipeAssistantReagents[id] then return true end
				local class = id and select(6, C_Item.GetItemInfoInstant(id))
				return class == 7 or class == 9 -- trade goods, recipes
			end
		end
		frame = frame.GetParent and frame:GetParent()
	end
	return false
end

-- Auctionator's "Auction" line: two prices in one row, the lowest less 1
-- copper, then the median less 1 copper (user, 2026-12-26), both of the last
-- look in Sell (AuctionHouseAssistant_Price). An item never looked at there
-- has no median: only the lowest then, that of Auctionator's own scan. The
-- lowest stands right under the Vendor price, the median in a column of its
-- own after it (user, 2026-12-26). Neither: no line. A reagent where you craft: one price, what the
-- cheapest on sale costs, as Auctionator's To Craft counts it. Its mean and
-- age of that price go. Its Vendor line stays, what a vendor pays you; where
-- you craft, what a vendor asks, and none for what no vendor sells (bolts,
-- leather; user, 2026-12-26). Those are the prices Auctionator has seen at
-- vendors, unlimited stock only, the same its To Craft counts with. What a
-- vendor sells has no Auction line there (user, 2026-12-26: threads, dyes).
local GAP = "     "   -- between the two prices
local BLANK = "|TInterface\\AddOns\\AuctionHouseAssistant\\Media\\Blank:1:%d|t"
local ruler
local function WidthOf(text)
	if not ruler then
		ruler = UIParent:CreateFontString(nil, "ARTWORK", "GameTooltipText")
		ruler:Hide()
	end
	ruler:SetText(text)
	return math.floor(ruler:GetStringWidth() + 0.5)
end

local function OurAuctionLine()
	local T = Auctionator and Auctionator.Tooltip
	if not (T and T.ShowTipWithPricingDBKey and T.AddAuctionTip) or T.ahaPrice then return end
	T.ahaPrice = true
	local link, count
	local fromVendor   -- the tooltip being filled says what a vendor asks
	local show = T.ShowTipWithPricingDBKey
	T.ShowTipWithPricingDBKey = function(tip, keys, itemLink, itemCount, ...)
		link, count, fromVendor = itemLink, itemCount, false
		local ok, err = pcall(show, tip, keys, itemLink, itemCount, ...)
		link, count = nil, nil
		if not ok then error(err, 0) end
	end
	-- scanned: Auctionator's price, already times the stack.
	T.AddAuctionTip = function(tip, scanned, countString, cannotAuction)
		if cannotAuction or fromVendor then return end
		countString = countString or ""
		local times = countString ~= "" and count or 1
		local ok, median, low, lowest
		if link and AuctionHouseAssistant_Price then ok, median, low, lowest = pcall(AuctionHouseAssistant_Price, nil, link) end
		if not ok then median, low, lowest = nil, nil, nil end
		local okB, buying = pcall(Buying, tip, link or "")
		buying = okB and buying
		if buying then
			local cheapest = type(scanned) == "number" and scanned > 0 and math.floor(scanned / times + 0.5)
			low, median = cheapest or lowest, nil
		end
		if not (low or buying) and type(scanned) == "number" and scanned > 0 then
			low = math.max(1, math.floor(scanned / times + 0.5) - 1)
		end
		if not (median or low) then return end
		local money = Auctionator.Utilities and Auctionator.Utilities.CreatePaddedMoneyString or GetMoneyString
		local function Text(one) return WHITE_FONT_COLOR:WrapTextInColorCode(money(one * times)) end
		tip:AddDoubleLine((Auctionator.Locales and Auctionator.Locales.Apply and Auctionator.Locales.Apply("AUCTION")
			or "Auction") .. countString,
			(low and Text(low) or "") .. (median and (low and GAP or "") .. Text(median) or ""))
	end
	local vendorTip = T.AddVendorTip
	if vendorTip then
		T.AddVendorTip = function(tip, price, countString, ...)
			local ok, buying = pcall(Buying, tip, link or "")
			if link and ok and buying then
				local id = tonumber(link:match("item:(%d+)"))
				local V = Auctionator.API and Auctionator.API.v1
				local okV, one = pcall(V and V.GetVendorPriceByItemID, "Auction House Assistant", id)
				if not (okV and type(one) == "number" and one > 0) then return end
				price = math.floor(one * (countString and countString ~= "" and count or 1) + 0.5)
				-- its Vendor line can be off in Auctionator: the Auction line stays then
				local C = Auctionator.Config
				fromVendor = C and C.Get and C.Options and C.Get(C.Options.VENDOR_TOOLTIPS) and true or false
			end
			-- two prices in the Auction line: the vendor's stands over the first
			local C, U = Auctionator.Config, Auctionator.Utilities
			local two, median, low
			if link and not (ok and buying) and AuctionHouseAssistant_Price and U and U.IsBound and U.CreatePaddedMoneyString
				and not U.IsBound({ C_Item.GetItemInfo(link) }) then
				two, median, low = pcall(AuctionHouseAssistant_Price, nil, link)
			end
			if two and median and low and price > 0 and C.Get(C.Options.VENDOR_TOOLTIPS) then
				countString = countString or ""
				local second = GAP .. U.CreatePaddedMoneyString(median * (countString ~= "" and count or 1))
				tip:AddDoubleLine(Auctionator.Locales.Apply("VENDOR") .. countString,
					WHITE_FONT_COLOR:WrapTextInColorCode(U.CreatePaddedMoneyString(price)) .. BLANK:format(WidthOf(second)))
				return
			end
			return vendorTip(tip, price, countString, ...)
		end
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
