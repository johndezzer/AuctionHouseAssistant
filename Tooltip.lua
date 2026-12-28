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

-- A small table in an item's tooltip, one for all of our addons: Vendor and
-- Auction (Auction House Assistant), In bags and In bank (Bag Assistant), in
-- the look of Professions Assistant's table of mobs (user, 2026-12-27: as
-- lines the prices stood at the far edge of a tooltip made wide by that
-- table). As wide as what is in it. The same code in both addons, the first
-- one loaded makes it: change it in both.
-- Add(tip, order, head, cells, counts): a column more, or that column anew; its
-- place goes by order; two cells: two prices under one head. counts: how many
-- are on sale at each, in a line under them. True when it is in.
-- IsLast(tip): nothing in the tooltip after the table.
-- Width(tip), Fit(tip, width): made as wide as the tables under it (user,
-- 2026-12-28: neat tables), the room shared among its columns.
AssistantTipTable = AssistantTipTable or (function()
	local PAD = 5
	-- a corner of the round coin's picture, where there is nothing
	local ROOM = " |TInterface\\MoneyFrame\\UI-CopperIcon:1:%d:0:0:64:64:0:1:0:1|t"
	local states = setmetatable({}, { __mode = "k" })
	local thinFont, rowFont, ruler
	-- what the game says of its own tooltip's lines can be a secret value, not to
	-- be compared (user, 2026-12-28: an error at the auction house)
	local function Secret(v) return type(issecretvalue) == "function" and issecretvalue(v) or false end

	local function Line(tip, n) return _G[tip:GetName() .. "TextLeft" .. n] end

	local function Wipe(s)
		for _, fs in ipairs(s.cells) do fs:Hide() end
		for _, tx in ipairs(s.texs) do tx:Hide() end
		s.cellsUsed, s.texsUsed = 0, 0
	end
	-- the ground and the frame's gold of our windows (user, 2026-12-28: "what
	-- blue is that? compare it with Damage's"), while the table is there
	local function Paint(tip, s)
		if not s.bg then
			s.bg = tip:CreateTexture(nil, "BACKGROUND", nil, 6)
			s.bg:SetPoint("TOPLEFT", tip, "TOPLEFT", 3, -3)
			s.bg:SetPoint("BOTTOMRIGHT", tip, "BOTTOMRIGHT", -3, 3)
			s.bg:SetColorTexture(0.020, 0.071, 0.098, 1)
		end
		s.bg:Show()
		s.painted = tip.NineSlice
		if s.painted and s.painted.SetBorderColor then s.painted:SetBorderColor(0.76, 0.54, 0.16, 1) end
	end
	local function Clear(s)
		Wipe(s)
		if s.bg then s.bg:Hide() end
		if s.painted and s.painted.SetBorderColor then s.painted:SetBorderColor(1, 1, 1, 1) end
		s.painted = nil
		for _, th in ipairs(s.thin) do th[1]:SetFontObject(th[2] or GameTooltipText) end
		s.thin, s.cols, s.first, s.mark, s.more, s.wide = {}, {}, nil, nil, nil, nil
	end
	local function State(tip)
		local s = states[tip]
		if not s then
			s = { cells = {}, texs = {}, thin = {}, cols = {}, cellsUsed = 0, texsUsed = 0 }
			states[tip] = s
			tip:HookScript("OnHide", function() Clear(s) end)
			if tip:HasScript("OnTooltipCleared") then tip:HookScript("OnTooltipCleared", function() Clear(s) end) end
		end
		return s
	end
	-- its lines are still the ones it was laid on
	local function Live(tip, s)
		if not (s.first and tip:NumLines() >= s.first + 3) then return false end
		local text = Line(tip, s.first + 1):GetText()
		return Secret(text) or s.mark == nil or text == s.mark
	end

	-- a line a few pixels high: the room over and under the table
	local function Thin(tip, s, n)
		if not thinFont then
			thinFont = CreateFont("AssistantTipTableThinFont")
			thinFont:SetFont(STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF", 3, "")
		end
		local fs = Line(tip, n)
		s.thin[#s.thin + 1] = { fs, fs:GetFontObject() }
		fs:SetFontObject(thinFont)
	end

	-- a row's line: a little higher than its words
	local function Row(tip, s, n)
		if not rowFont then
			rowFont = CreateFont("AssistantTipTableRowFont")
			local file, size = GameTooltipText:GetFont()
			rowFont:SetFont(file or STANDARD_TEXT_FONT, (size or 12) + 4, "")
		end
		local fs = Line(tip, n)
		s.thin[#s.thin + 1] = { fs, fs:GetFontObject() }
		fs:SetFontObject(rowFont)
	end

	local function Cell(tip, s, text, r, g, b)
		s.cellsUsed = s.cellsUsed + 1
		local fs = s.cells[s.cellsUsed]
		if not fs then
			fs = tip:CreateFontString(nil, "ARTWORK", "GameTooltipText")
			fs:SetJustifyH("LEFT")
			fs:SetWordWrap(false)
			s.cells[s.cellsUsed] = fs
		end
		fs:ClearAllPoints()
		fs:SetWidth(0)
		fs:SetText(text)
		fs:SetTextColor(r, g, b)
		fs:Show()
		return fs, math.ceil(fs:GetStringWidth())
	end
	local function Tex(tip, s, layer, r, g, b, a)
		s.texsUsed = s.texsUsed + 1
		local tx = s.texs[s.texsUsed]
		if not tx then
			tx = tip:CreateTexture(nil, "BORDER")
			s.texs[s.texsUsed] = tx
		end
		tx:SetDrawLayer(layer)
		tx:SetColorTexture(r, g, b, a)
		tx:ClearAllPoints()
		tx:Show()
		return tx
	end

	-- a line more, under the prices; not when something stands under the table
	local function More(tip, s)
		if s.more or tip:NumLines() ~= s.first + 3 then return end
		local th = table.remove(s.thin)
		th[1]:SetFontObject(th[2] or GameTooltipText)
		Row(tip, s, s.first + 3)
		tip:AddLine(" ")
		Thin(tip, s, s.first + 4)
		s.more = true
	end

	local function Lay(tip, s, extra, rest)   -- room more in each cell, and in the last
		Wipe(s)
		local head, vals = Line(tip, s.first + 1), Line(tip, s.first + 2)
		local foot = s.more and Line(tip, s.first + 3) or vals
		local function Up(x, from, point)   -- a line down to the table's foot
			local tx = Tex(tip, s, "ARTWORK", 0.12, 0.22, 0.25, 1)
			tx:SetWidth(1)
			tx:SetPoint("TOPLEFT", head, point, x, from)
			tx:SetPoint("BOTTOMLEFT", foot, "BOTTOMLEFT", x, -1)
		end
		local x = 0
		for k, col in ipairs(s.cols) do
			Up(x, 1, "TOPLEFT")
			local h, need = Cell(tip, s, col.head, 1, 0.80, 0.39)
			local at = x
			for i, text in ipairs(col.cells) do
				if i > 1 then Up(at, -1, "BOTTOMLEFT") end
				local many = col.counts and col.counts[i] and "\195\151" .. col.counts[i]
				-- no line for it: after the price
				if many and not s.more then text = text .. " |cff999999" .. many .. "|r" end
				local fs, w = Cell(tip, s, text, 1, 1, 1)
				local under, uw
				if many and s.more then
					under, uw = Cell(tip, s, many, 0.6, 0.6, 0.6)
					w = math.max(w, uw)
				end
				-- a head wider than its prices: the last one takes the rest
				if i == #col.cells then w = math.max(w, x + need - at) end
				w = w + extra + (k == #s.cols and i == #col.cells and rest or 0)
				fs:SetPoint("LEFT", vals, "LEFT", at + PAD, 0)
				if under then under:SetPoint("LEFT", foot, "LEFT", at + PAD, 0) end
				at = at + w + PAD * 2
			end
			h:SetPoint("LEFT", head, "LEFT", x + PAD, 0)
			x = at
		end
		Up(x, 1, "TOPLEFT")
		local band = Tex(tip, s, "BORDER", 0.060, 0.125, 0.160, 1)
		band:SetPoint("TOPLEFT", head, "TOPLEFT", 0, 1)
		band:SetPoint("BOTTOMLEFT", head, "BOTTOMLEFT", 0, -1)
		band:SetWidth(x)
		for _, at in ipairs({ { head, "TOPLEFT", 1 }, { head, "BOTTOMLEFT", -1 }, { foot, "BOTTOMLEFT", -1 } }) do
			local tx = Tex(tip, s, "ARTWORK", 0.12, 0.22, 0.25, 1)
			tx:SetHeight(1)
			tx:SetWidth(x)
			tx:SetPoint("LEFT", at[1], at[2], 0, at[3])
		end
		-- the tooltip no narrower than the table: its line holds that much room
		-- The picture in it grows with the line's font: measured, and set right.
		-- With tables under it they hold the width (Fit).
		if s.wide then
			head:SetText(ROOM:format(1))
		else
			-- measured in a text of ours, in the same font: not a secret there
			if not ruler then
				ruler = UIParent:CreateFontString(nil, "ARTWORK", "GameTooltipText")
				ruler:SetFontObject(rowFont)
				ruler:Hide()
			end
			ruler:SetText(ROOM:format(x))
			local w = ruler:GetStringWidth()
			head:SetText(ROOM:format(w > x + 1 and math.max(1, math.floor(x * x / w)) or x))
		end
		s.mark = head:GetText()
		if Secret(s.mark) then s.mark = nil end
		return x
	end
	local function Draw(tip, s)
		s.width = Lay(tip, s, 0, 0)
		local room = (s.wide or 0) - s.width
		if room > 0 then
			local n = 0
			for _, col in ipairs(s.cols) do n = n + #col.cells end
			local each = math.floor(room / n)
			Lay(tip, s, each, room - each * n)
		end
		Paint(tip, s)
	end

	local M = {}
	function M.Add(tip, order, head, cells, counts)
		if not (tip:GetName() and cells[1]) then return false end
		local s = State(tip)
		if not Live(tip, s) then
			Clear(s)
			s.first = tip:NumLines() + 1
			for _ = 1, 4 do tip:AddLine(" ") end
			Thin(tip, s, s.first)
			Row(tip, s, s.first + 1)
			Row(tip, s, s.first + 2)
			Thin(tip, s, s.first + 3)
		end
		for i = #s.cols, 1, -1 do
			if s.cols[i].order == order then table.remove(s.cols, i) end
		end
		s.cols[#s.cols + 1] = { order = order, head = head, cells = cells, counts = counts }
		if counts and next(counts) then More(tip, s) end
		table.sort(s.cols, function(a, b) return a.order < b.order end)
		Draw(tip, s)
		return true
	end
	function M.IsLast(tip)
		local s = states[tip]
		return s and Live(tip, s) and tip:NumLines() == s.first + (s.more and 4 or 3) or false
	end
	function M.Width(tip)
		local s = states[tip]
		return s and Live(tip, s) and s.width or 0
	end
	function M.Fit(tip, width)
		local s = states[tip]
		if not (s and Live(tip, s)) then return end
		s.wide = width
		Draw(tip, s)
	end
	return M
end)()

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
-- Both are columns of the small table above; lines only where one tooltip
-- lists several items (a letter's), each with its own prices.
local listed = setmetatable({}, { __mode = "k" })   -- [tip]: true while it is such a tooltip
local function Column(tip, order, name, countString, cells, counts)
	if listed[tip] == true then return false end
	local L = Auctionator.Locales and Auctionator.Locales.Apply
	local ok, done = pcall(AssistantTipTable.Add, tip, order, (L and L(name) or name) .. (countString or ""), cells, counts)
	if not ok then Report("Tooltip table", done) end
	return ok and done
end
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
		local ok, median, low, lowest, nLow, nMedian
		if link and AuctionHouseAssistant_Price then
			ok, median, low, lowest, nLow, nMedian = pcall(AuctionHouseAssistant_Price, nil, link)
		end
		if not ok then median, low, lowest, nLow, nMedian = nil, nil, nil, nil, nil end
		local okB, buying = pcall(Buying, tip, link or "")
		buying = okB and buying
		if buying then
			local cheapest = type(scanned) == "number" and scanned > 0 and math.floor(scanned / times + 0.5)
			-- of our last request when it has it, with how many there are
			low, median = nLow and lowest or cheapest or lowest, nil
		end
		if not (low or buying) and type(scanned) == "number" and scanned > 0 then
			low = math.max(1, math.floor(scanned / times + 0.5) - 1)
		end
		if not (median or low) then return end
		local money = Auctionator.Utilities and Auctionator.Utilities.CreatePaddedMoneyString or GetMoneyString
		local function Text(one) return WHITE_FONT_COLOR:WrapTextInColorCode(money(one * times)) end
		local cells, counts = {}, {}
		if low then cells[1], counts[1] = Text(low), nLow end
		if median then
			cells[#cells + 1] = Text(median)
			counts[#cells] = nMedian
		end
		if Column(tip, 2, "AUCTION", countString, cells, counts) then return end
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
			local C, U = Auctionator.Config, Auctionator.Utilities
			if not (price > 0 and C.Get(C.Options.VENDOR_TOOLTIPS)) then return end
			local money = U and U.CreatePaddedMoneyString or GetMoneyString
			if Column(tip, 1, "VENDOR", countString, { WHITE_FONT_COLOR:WrapTextInColorCode(money(price)) }) then
				-- the game's own price goes, as with Auctionator's line
				if not Auctionator.Constants.IsRetail and GameTooltip_ClearMoney then GameTooltip_ClearMoney(tip) end
				return
			end
			-- two prices in the Auction line: the vendor's stands over the first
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
	local several = T.ShowTipWithMultiplePricing
	if several then
		-- its items come at once or, their data not there yet, later: known by
		-- the tooltip until that is cleared
		T.ShowTipWithMultiplePricing = function(tip, ...)
			if listed[tip] == nil then
				tip:HookScript("OnTooltipCleared", function(self) listed[self] = false end)
				tip:HookScript("OnHide", function(self) listed[self] = false end)
			end
			listed[tip] = true
			return several(tip, ...)
		end
	end
	if T.AddAuctionMeanTip then T.AddAuctionMeanTip = function() end end
	if T.AddAuctionAgeTip then T.AddAuctionAgeTip = function() end end
end

-- Auctionator fills one tooltip at a time and waits for the item's data with
-- a lock that all items share. An item whose data never comes, or whose name
-- it can't make out (a random suffix), leaves it shut: no Vendor and Auction
-- lines on anything until a reload (user, 2026-12-26). Ours has no lock: each
-- tooltip waits for its own item, and one it can't make out goes by its plain
-- item number.
local function OurWaiting()
	local T, U = Auctionator and Auctionator.Tooltip, Auctionator and Auctionator.Utilities
	if not (T and T.ShowTipWithPricing and T.ShowTipWithPricingDBKey and U and U.DBKeyFromLink) or T.ahaWaiting then return end
	T.ahaWaiting = true
	local waits, hooked = setmetatable({}, { __mode = "k" }), setmetatable({}, { __mode = "k" })
	T.ShowTipWithPricing = function(tip, link, count)
		if not link or Auctionator.Database == nil then return end
		if not hooked[tip] then
			hooked[tip] = true
			-- another item in it: too late for this one's prices
			if tip.HookScript then pcall(tip.HookScript, tip, "OnTooltipCleared", function(self) waits[self] = nil end) end
		end
		local mine, late = {}, false
		waits[tip] = mine
		local function Fill(keys)
			if waits[tip] ~= mine then return end
			waits[tip] = nil
			if late and not tip:IsShown() then return end
			T.ShowTipWithPricingDBKey(tip, keys, link, count)
			if late or not Auctionator.Constants.IsRetail then tip:Show() end
		end
		U.DBKeyFromLink(link, Fill)
		if waits[tip] == mine then
			local id = C_Item.GetItemInfoInstant(link)
			local key = U.BasicDBKeyFromLink and U.BasicDBKeyFromLink(link)
			if id and key and C_Item.IsItemDataCachedByID(id) then Fill({ key }) end
		end
		late = true
	end
end

-- The game's own "Sell Price" line says what Auctionator's Vendor line does:
-- out, the Vendor line stays (user, 2026-12-26). The worn item beside it has
-- no Vendor line and keeps its price.
local function NoSellPrice()
	local P, types = TooltipDataProcessor, Enum and Enum.TooltipDataLineType
	if not (P and P.AddLinePreCall and types and types.SellPrice) then return end
	P.AddLinePreCall(types.SellPrice, function(tip)
		if tip ~= GameTooltip and tip ~= ItemRefTooltip then return end
		local C = Auctionator and Auctionator.Database and Auctionator.Config
		if C and C.Get and C.Get(C.Options.VENDOR_TOOLTIPS) then return true end
	end)
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:SetScript("OnEvent", function()
	local ok, err = pcall(RestoreAuctionator)
	if not ok then Report("Auctionator tooltips", err) end
	ok, err = pcall(OurAuctionLine)
	if not ok then Report("Auction tooltip line", err) end
	ok, err = pcall(OurWaiting)
	if not ok then Report("Auctionator tooltips", err) end
	ok, err = pcall(NoSellPrice)
	if not ok then Report("Sell Price line", err) end
end)

end)
