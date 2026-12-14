-- Item tooltips: nothing of ours (user, 2026-12-12: the price table was laid
-- out after Miruz0's Auction assistant; "remove the whole block"). The price
-- in tooltips is Auctionator's again.
local _, ns = ...
if ns.off then return end -- the old addon is on (Guard.lua)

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

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:SetScript("OnEvent", function()
	local ok, err = pcall(RestoreAuctionator)
	if not ok then Report("Auctionator tooltips", err) end
end)
