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

-- A small table in an item's tooltip, one for all of our addons: what one costs,
-- a price a row (user, 2026-12-30, by a drawing: side by side they made the
-- tooltip too wide): Vendor, Auction min and median (Auction House Assistant), and
-- how many are on sale at that price. In the look of Professions Assistant's
-- table of mobs (user, 2026-12-27: as lines the prices stood at the far edge of
-- a tooltip made wide by that table). The same code in Auction House Assistant
-- and Bag Assistant, the first one loaded makes it: change it in both.
-- Add(tip, order, name, price, count, per): a row more, or that row anew; its
-- place goes by order; count: a text or nil, the column "#" is there when a row
-- has one; per: the head over the prices. True when it is in.
-- Corner(tip, text, name): how many you have, at the right of the item's name
-- (user, the same day), nil: gone. Least(tip): the width that takes.
-- IsLast(tip): nothing in the tooltip after the table.
-- Width(tip), Needs(tip): what it and each of its columns take, edges too.
-- Fit(tip, width, widths): made as wide as the tables under it (user,
-- 2026-12-28: neat tables), its columns too; without widths the names and
-- the prices share the room in halves. Not called: as wide as the tooltip (user, 2027-01-01: next to
-- a long text it ended halfway).
AssistantTipTable = AssistantTipTable or (function()
	local PAD = 5
	local EDGE = 10   -- of the game's tooltip: from its frame to its words
	local BLANK = "\194\160"   -- a line of spaces at the end the game leaves out of the height
	-- a corner of the round coin's picture, where there is nothing
	local ROOM = " |TInterface\\MoneyFrame\\UI-CopperIcon:1:%d:0:0:64:64:0:1:0:1|t"
	local states = setmetatable({}, { __mode = "k" })
	local thinFont, rowFont, ruler, nameRuler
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
		-- the last first: a line can be in it twice, its own font the earlier
		for i = #s.thin, 1, -1 do s.thin[i][1]:SetFontObject(s.thin[i][2] or GameTooltipText) end
		s.thin, s.rows, s.first, s.last, s.mark, s.wide, s.widths = {}, {}, nil, nil, nil, nil, nil
	end
	-- the room for words in the tooltip as it is now, 0: kept secret
	local function Inner(tip)
		local w = tip:GetWidth()
		return not Secret(w) and math.floor((w or 0) - EDGE * 2 + 0.5) or 0
	end
	local Follow
	-- Professions Assistant's tables hold the width themselves (raWide)
	local function Uncorner(tip, s)
		if s.corner then s.corner:Hide() end
		if s.least and not tip.raWide and tip.SetMinimumWidth then tip:SetMinimumWidth(0) end
		s.least = nil
	end
	local function State(tip)
		local s = states[tip]
		if not s then
			s = { cells = {}, texs = {}, thin = {}, rows = {}, cellsUsed = 0, texsUsed = 0 }
			states[tip] = s
			local function Gone()
				Clear(s)
				Uncorner(tip, s)
			end
			tip:HookScript("OnHide", Gone)
			tip:HookScript("OnSizeChanged", function(self) Follow(self) end)
			if tip:HasScript("OnTooltipCleared") then tip:HookScript("OnTooltipCleared", Gone) end
		end
		return s
	end
	-- its lines are still the ones it was laid on
	local function Live(tip, s)
		if not (s.first and tip:NumLines() >= s.last) then return false end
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

	-- A price cut after each of its coins, so that the coins of all the rows
	-- stand under each other: { gold's part, silver's, copper's }, some nil; nil:
	-- not such a text.
	local COINS = { "UI%-GoldIcon", "UI%-SilverIcon", "UI%-CopperIcon" }
	local function Parts(price)
		local parts, found = {}, false
		local rest = price:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub(".-|T.-|t", function(part)
			for i, coin in ipairs(COINS) do
				if part:find(coin) and not parts[i] then
					parts[i], found = part, true
					return ""
				end
			end
		end)
		if found and not rest:find("%S") then return parts end
	end

	-- The table drawn, the first two columns sharing the room left over, or all as
	-- Fit said. What each column needs is kept (Needs).
	local function Lay(tip, s)
		Wipe(s)
		s.inner = Inner(tip)
		local cols, per = 2, nil
		for _, row in ipairs(s.rows) do
			if row.count then cols = 3 end
			per = row.per or per
		end
		local lines, needs = {}, { 0, 0, 0 }
		local function Put(li, ci, text, r, g, b)
			local fs, w = Cell(tip, s, text, r, g, b)
			lines[li][ci], needs[ci] = fs, math.max(needs[ci], w)
		end
		lines[1] = {}
		for ci, text in ipairs({ "Price", per or "", "#" }) do
			if ci <= cols then Put(1, ci, text, 1, 0.80, 0.39) end
		end
		local coins, sums = { 0, 0, 0 }, {}
		for i, row in ipairs(s.rows) do
			lines[i + 1] = {}
			Put(i + 1, 1, row.name, 1, 1, 1)
			if row.count then Put(i + 1, 3, row.count, 1, 1, 1) end
			local parts = Parts(row.price)
			if parts then
				sums[i + 1] = {}
				for c = 1, 3 do
					if parts[c] then
						local fs, w = Cell(tip, s, parts[c], 1, 1, 1)
						sums[i + 1][c], coins[c] = fs, math.max(coins[c], w)
					end
				end
			else
				Put(i + 1, 2, row.price, 1, 1, 1)
			end
		end
		needs[2] = math.max(needs[2], coins[1] + coins[2] + coins[3])
		needs[cols + 1] = nil
		local total = 0
		for ci = 1, cols do
			needs[ci] = needs[ci] + PAD * 2
			total = total + needs[ci]
		end
		s.needs, s.width = needs, total

		local widths = s.widths and #s.widths == cols and s.widths
		if not widths then
			-- the names and the prices share the room in halves (user, 2027-01-01: all
			-- of it went to the names), unless one of them needs more; "#" as it is
			local room = math.max(s.wide or s.inner, total) - (needs[3] or 0)
			local first = math.min(math.max(math.floor(room / 2), needs[1]), room - needs[2])
			widths = { first, room - first, needs[3] }
		end
		local edges = { 0 }
		for ci = 1, cols do edges[ci + 1] = edges[ci] + widths[ci] end
		local wide = edges[cols + 1]
		local head = Line(tip, s.first + 1)
		local foot = Line(tip, s.first + #lines)
		local function Across(line, point, y)
			local tx = Tex(tip, s, "ARTWORK", 0.12, 0.22, 0.25, 1)
			tx:SetHeight(1)
			tx:SetWidth(wide)
			tx:SetPoint("LEFT", line, point, 0, y)
		end
		Across(head, "TOPLEFT", 1)
		for li, cells in ipairs(lines) do
			local line = Line(tip, s.first + li)
			Across(line, "BOTTOMLEFT", -1)
			for ci = 1, cols do
				if cells[ci] then cells[ci]:SetPoint("LEFT", line, "LEFT", edges[ci] + PAD, 0) end
			end
			local x = edges[2] + PAD
			for c = 1, 3 do
				x = x + coins[c]
				local fs = sums[li] and sums[li][c]
				if fs then fs:SetPoint("RIGHT", line, "LEFT", x, 0) end
			end
		end
		for ci = 1, cols + 1 do
			local tx = Tex(tip, s, "ARTWORK", 0.12, 0.22, 0.25, 1)
			tx:SetWidth(1)
			tx:SetPoint("TOPLEFT", head, "TOPLEFT", edges[ci], 1)
			tx:SetPoint("BOTTOMLEFT", foot, "BOTTOMLEFT", edges[ci], -1)
		end
		local function Band(line, x, w)
			local band = Tex(tip, s, "BORDER", 0.060, 0.125, 0.160, 1)
			band:SetPoint("TOPLEFT", line, "TOPLEFT", x, 1)
			band:SetPoint("BOTTOMLEFT", line, "BOTTOMLEFT", x, -1)
			band:SetWidth(w)
		end
		Band(head, 0, wide)
		-- no number: the cell in the head's colour, not a hole (user, 2026-12-30)
		for i, row in ipairs(s.rows) do
			if cols == 3 and not row.count then Band(Line(tip, s.first + 1 + i), edges[3], widths[3]) end
		end
		-- the tooltip no narrower than the table: its line holds that much room
		-- The picture in it grows with the line's font: measured, and set right.
		-- With tables under it they hold the width (Fit). Only what it needs, not
		-- what it was drawn out to: the tooltip could never get narrower again.
		if s.wide then
			head:SetText(ROOM:format(1))
		else
			-- measured in a text of ours, in the same font: not a secret there
			if not ruler then
				ruler = UIParent:CreateFontString(nil, "ARTWORK", "GameTooltipText")
				ruler:SetFontObject(rowFont)
				ruler:Hide()
			end
			ruler:SetText(ROOM:format(total))
			local w = ruler:GetStringWidth()
			head:SetText(ROOM:format(w > total + 1 and math.max(1, math.floor(total * total / w)) or total))
		end
		s.mark = head:GetText()
		if Secret(s.mark) then s.mark = nil end
		Paint(tip, s)
	end

	-- The tooltip has another width, by a line of anyone's: the table goes along.
	function Follow(tip)
		local s = states[tip]
		if s and not s.wide and s.inner and Live(tip, s) and Inner(tip) ~= s.inner then Lay(tip, s) end
	end

	local M = {}
	function M.Add(tip, order, name, price, count, per)
		if not (tip:GetName() and name and price) then return false end
		local s = State(tip)
		if not Live(tip, s) then
			Clear(s)
			s.first = tip:NumLines() + 1
			s.last = s.first + 2
			for _ = 1, 3 do tip:AddLine(" ") end
			Thin(tip, s, s.first)
			Row(tip, s, s.first + 1)
			Thin(tip, s, s.last)
		end
		local at
		for i, row in ipairs(s.rows) do
			if row.order == order then at = i end
		end
		if not at then
			-- the line under the table becomes the row's, a new one under it; not
			-- when something else stands there already
			if tip:NumLines() ~= s.last then return false end
			Line(tip, s.last):SetText(BLANK)
			Row(tip, s, s.last)
			tip:AddLine(" ")
			s.last = s.last + 1
			Thin(tip, s, s.last)
			at = #s.rows + 1
		end
		s.rows[at] = { order = order, name = name, price = price, count = count, per = per }
		table.sort(s.rows, function(a, b) return a.order < b.order end)
		Lay(tip, s)
		-- once more when it is all there: a width that went and came back in
		-- between is no change to the game
		if not s.due then
			s.due = true
			C_Timer.After(0, function()
				s.due = nil
				Follow(tip)
			end)
		end
		return true
	end
	function M.Corner(tip, text, name)
		local s = State(tip)
		Uncorner(tip, s)
		if not (text and tip:GetName()) then return false end
		if not s.corner then
			s.corner = tip:CreateFontString(nil, "ARTWORK", "GameTooltipHeaderText")
			s.corner:SetJustifyH("RIGHT")
			s.corner:SetPoint("TOPRIGHT", tip, "TOPRIGHT", -EDGE, -EDGE)
		end
		s.corner:SetText(text)
		s.corner:Show()
		-- never over the name
		local first = Line(tip, 1)
		local w = first and first:GetStringWidth() or 0
		if Secret(w) then
			if not nameRuler then
				nameRuler = UIParent:CreateFontString(nil, "ARTWORK", "GameTooltipHeaderText")
				nameRuler:Hide()
			end
			nameRuler:SetText(name or "")
			w = nameRuler:GetStringWidth()
		end
		s.least = math.ceil(w + s.corner:GetStringWidth()) + PAD * 3
		if tip.SetMinimumWidth and not tip.raWide then tip:SetMinimumWidth(s.least + EDGE * 2) end
		return true
	end
	function M.Least(tip)
		local s = states[tip]
		return s and s.least or 0
	end
	function M.IsLast(tip)
		local s = states[tip]
		return s and Live(tip, s) and tip:NumLines() == s.last or false
	end
	function M.Width(tip)
		local s = states[tip]
		return s and Live(tip, s) and s.width or 0
	end
	function M.Needs(tip)
		local s = states[tip]
		return s and Live(tip, s) and s.needs or nil
	end
	function M.Fit(tip, width, widths)
		local s = states[tip]
		if not (s and Live(tip, s)) then return end
		s.wide, s.widths = width, widths
		Lay(tip, s)
	end
	return M
end)()

-- Auctionator's "Auction" line: two prices in one row, the lowest less 1
-- copper, then the median less 1 copper (user, 2026-12-26), both of the last
-- look in Sell (AuctionHouseAssistant_Price). An item never looked at there
-- has no median: only the lowest then, that of Auctionator's own scan. The
-- lowest stands right under the Vendor price, the median under that (user,
-- 2026-12-26), each with its own name, not both as Auction (user, 2026-12-28).
-- Beside each how many are on sale at just that price, so that one stray cheap
-- piece is seen for what it is (user, 2026-12-30), under "#", as in Craft;
-- nothing there where only Auctionator's scan has a price, it does not
-- say how many. Neither: no line. A reagent where you craft: one price, what the
-- cheapest on sale costs, as Auctionator's To Craft counts it. Its mean and
-- age of that price go. Its Vendor line stays, what a vendor pays you; where
-- you craft, what a vendor asks, and none for what no vendor sells (bolts,
-- leather; user, 2026-12-26). Those are the prices Auctionator has seen at
-- vendors, unlimited stock only, the same its To Craft counts with. What a
-- vendor sells has no Auction line there (user, 2026-12-26: threads, dyes).
-- Both are rows of the small table above; lines only where one tooltip
-- lists several items (a letter's), each with its own prices.
local listed = setmetatable({}, { __mode = "k" })   -- [tip]: true while it is such a tooltip
-- not words of Auctionator's; whole ones, a row has the room (user, 2026-12-30)
local NAMES = { MIN = "Auction min", MEDIAN = "Auction median" }
-- number: how many on sale at that price, nil when not known
-- "Per Unit": as over the reagents in the profession window (user, 2026-12-30)
local function PriceRow(tip, order, name, countString, price, number)
	if listed[tip] == true then return false end
	local L = Auctionator.Locales and Auctionator.Locales.Apply
	local ok, done = pcall(AssistantTipTable.Add, tip, order, NAMES[name] or L and L(name) or name, price,
		number and tostring(number), countString and countString ~= "" and "For" .. countString or "Per Unit")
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
			-- of our last request when it has it
			low, median = nLow and lowest or cheapest or lowest, nil
		end
		if not (low or buying) and type(scanned) == "number" and scanned > 0 then
			low = math.max(1, math.floor(scanned / times + 0.5) - 1)
		end
		if not (median or low) then return end
		local money = Auctionator.Utilities and Auctionator.Utilities.CreatePaddedMoneyString or GetMoneyString
		local function Text(one) return WHITE_FONT_COLOR:WrapTextInColorCode(money(one * times)) end
		-- the numbers are of the prices shown: with no price of our own, none
		local inTable = low and PriceRow(tip, 2, "MIN", countString, Text(low), nLow)
		if median then inTable = PriceRow(tip, 3, "MEDIAN", countString, Text(median), nMedian) or inTable end
		if inTable then return end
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
			if PriceRow(tip, 1, "VENDOR", countString, WHITE_FONT_COLOR:WrapTextInColorCode(money(price))) then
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
