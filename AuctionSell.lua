-- Auction house, Sell tab (user, 2026-12-07).
--  * Gear: the game lists every auction of the item you sell whatever its
--    suffix ("of the Eagle", "of the Monkey") or item level, so its count and
--    the price it puts in can come from other variants. Here the list shows
--    first the auctions exactly like yours (same name with its suffix, same
--    item level), then a gold line (no text), then the other variants in the
--    game's order: for when there are none or few. The price put in for you
--    is one step under the median (AutoPrice), once all auctions are in.
--  * Everything you sell, gear and stacks alike: a panel beside the window,
--    on its right: how many are on sale, the lowest price and the median, in
--    coins, one under another; for gear the exact ones, a gap, then the
--    other variants. A few cheapest auctions far under the rest (dumps) in
--    red, and the lowest counted from the first one above them. The median is always of
--    the group's own prices, however few (user, 2026-12-08: of the exact
--    ones, not of every variant). Under each group, for that group alone:
--    your price against its lowest (red when well under it: money left
--    behind), and two buttons that put a price in: Min, one copper under
--    that lowest (the same price when the lowest is yours), and Median, one
--    copper under the median. Posting stays your own click on Create Auction.
--    For stacks the prices are per item and a big stack counts as many.
--  * Price history (see below): every full look kept, drawn as a chart
--    right of the panel.
-- Only the game's own Sell tab (Blizzard_AuctionHouseUI), not Auctionator.
-- Nothing protected: the list's data provider, its selection and paging.
local _, ns = ...
if ns.off then return end -- the old addon is on (Guard.lua)

local MAX_RESULTS = 500 -- pages in more auctions up to this many rows
-- Your price this far under the lowest: shown in red.
local UNDER_WARN = 10 -- percent
-- A gap this big between the cheapest auctions and the rest makes them dumps:
-- shown in red, and the Min button goes by the first one above them.
local DUMP_SHARE = 0.30

local sell, list, cSell
local origGet, origNum, origBest
local wrapped = false

local function Report(step, err)
	if AuctionHouseAssistant_ReportError then AuctionHouseAssistant_ReportError(step, err) end
end

-- ------------------------------------------------------------ prices
-- Coins as the game's price columns show them (user, 2026-12-07): a number
-- and its coin icon, from the biggest coin that is not 0 down, zeros
-- included (1 gold 14 silver 0 copper). No GetCoinTextureString in this client.
local ICON = {
	-- The gold icon fills its square, the others have a margin: 2 more
	-- pixels before it, so the gap matches silver's (user, 2026-12-08).
	g = "|TInterface\\MoneyFrame\\UI-GoldIcon:13:13:4:0|t",
	s = "|TInterface\\MoneyFrame\\UI-SilverIcon:13:13:2:0|t",
	c = "|TInterface\\MoneyFrame\\UI-CopperIcon:13:13:2:0|t",
}

local function CoinParts(c)
	local g, s, k = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
	return g > 0 and (g .. ICON.g) or nil,
		(g > 0 or s > 0) and (s .. ICON.s) or nil,
		k .. ICON.c
end

-- The middle price once sorted; with an even count, halfway between the two
-- middle ones. Unlike the average, one auction at a silly price barely moves it.
local function Median(p)
	local n = #p
	if n == 0 then return nil end
	if n % 2 == 1 then return p[(n + 1) / 2] end
	return math.floor((p[n / 2] + p[n / 2 + 1]) / 2 + 0.5)
end

local function Percent(a, b)
	return math.floor(math.abs(a - b) / b * 100 + 0.5)
end

-- How the price you typed stands against the lowest on sale: "+107%",
-- "-60%" (red: money left behind), short to fit the column.
local function Versus(price, low)
	if not (price and price > 0 and low and low > 0) then return nil end
	local p = Percent(price, low)
	if price == low then return "|cff40ff40same|r" end
	if price < low then
		if p == 0 then return "|cff40ff40just under|r" end
		return ("|cff%s-%d%%|r"):format(p >= UNDER_WARN and "ff4040" or "40ff40", p)
	end
	if p == 0 then return "|cffffd100just over|r" end
	return ("|cffffd100+%d%%|r"):format(p)
end

-- The smallest price step: 1 copper, or 1 silver where the auction house
-- takes whole silver only.
local function Step()
	if C_AuctionHouse.SupportsCopperValues and not C_AuctionHouse.SupportsCopperValues() then
		return 100
	end
	return 1
end

-- One step under a price (user, 2026-12-07): first in line before it.
local function Under(price)
	local step = Step()
	local v = price - 1
	v = v - v % step
	if v <= 0 then return price end
	return v
end

-- The first price that is not a dump (prices sorted), and how many dumps
-- come before it. Dumps: the cheapest few, a quarter of the auctions at
-- most, with a gap of DUMP_SHARE or more up to the next price. Many at a low
-- price are the market, not dumps (user, 2026-12-08: 15 of 32 at 41-50s were
-- taken for dumps for being 30% under a median of 77s, pushed up by dear
-- ones). Under 4 auctions: no dumps, too few to tell.
local function NormalLow(prices)
	local n = #prices
	if n == 0 then return nil, 0 end
	local cut = 0
	for i = 1, math.floor(n / 4) do
		local nxt = prices[i + 1]
		if nxt and prices[i] <= nxt * (1 - DUMP_SHARE) then cut = i end
	end
	return prices[cut + 1], cut
end

-- Of one price, that price; of two, halfway between them.
local function MedianOf(prices)
	return Median(prices)
end

-- ------------------------------------------------------------ the panel
-- Beside the auction house window, on its right: not over the list or the
-- Sell fields (user, 2026-12-07). Same look as the quest chain panel.
-- Rows: a gold heading, or a name on the left and its sum on the right.
-- Sums in three columns, gold, silver, copper, each number right-aligned in
-- its own, so the coins stand one under another as in the game's list.
local PANEL_W, PAD, ROW_GAP, GROUP_GAP = 220, 10, 4, 10
local COL_C, COL_S, COL_G = 34, 38, 56 -- column widths, copper on the right
local NUM_FONT = _G.Number13FontWhite and "Number13FontWhite" or "GameFontHighlight"
local FONTS = {
	head = "GameFontNormal", label = "GameFontHighlight", value = "GameFontHighlight",
	g = NUM_FONT, s = NUM_FONT, c = NUM_FONT,
}
local panel

-- The look of the auction house's lists (user, 2026-12-08: not black, not
-- marble, the colour exactly): Look.lua, with the rock read off the auction
-- house frame itself.
local function Rock()
	local src = AuctionHouseFrame and AuctionHouseFrame.Bg
	return src and src.GetTexture and src:GetTexture() or nil
end

-- Each panel in a window frame of its own with a title, as the auction
-- house's (user, 2026-12-08), its content in an inset as the game's lists:
-- p.shell is shown and hidden, p stays shown inside it.
local SHELL_GAP = -5 -- frames edge to edge (user, 2026-12-08): measured, 14 left ~19 of empty space
local function Shell(p, anchor, width, title)
	local a = anchor.shell or anchor -- the window, or the frame on its right
	local shell = ns.AHShell(a, title, Rock())
	-- As tall as the auction house window (user, 2026-12-08).
	shell:SetPoint("TOPLEFT", a, "TOPRIGHT", SHELL_GAP, 0)
	shell:SetPoint("BOTTOMLEFT", a, "BOTTOMRIGHT", SHELL_GAP, 0)
	shell:SetWidth(width + ns.SHELL_L + ns.SHELL_R)
	p:SetParent(shell)
	ns.AHInset(p, shell, Rock())
	p.shell = shell
	shell:Hide()
end

-- One group only (stacks; gear with only exact ones or only other variants):
-- both panels half as tall (user, 2026-12-08: the lower half stood empty).
local half = false

-- The inset's height: the window's (or half of it) less the frame's title
-- bar and bottom.
local function InsetHeight()
	local total = AuctionHouseFrame and AuctionHouseFrame:GetHeight() or 0
	if half then total = math.floor(total / 2) end
	return total - ns.SHELL_T - ns.SHELL_B
end

local function Panel()
	if panel then return panel end
	panel = CreateFrame("Frame", nil, AuctionHouseFrame)
	Shell(panel, AuctionHouseFrame, PANEL_W, "On sale now")
	panel.pools = { head = {}, label = {}, value = {}, g = {}, s = {}, c = {} }
	panel.buttons = {}
	return panel
end

-- Full height or half: the panel's frame from the window's top down; the
-- history beside it follows (its frame hangs on this one's top and bottom).
local function SetHalf(h)
	half = h and true or false
	local s = Panel().shell
	s:ClearAllPoints()
	s:SetPoint("TOPLEFT", AuctionHouseFrame, "TOPRIGHT", SHELL_GAP, 0)
	if half then
		s:SetHeight(math.floor((AuctionHouseFrame:GetHeight() or 0) / 2))
	else
		s:SetPoint("BOTTOMLEFT", AuctionHouseFrame, "BOTTOMRIGHT", SHELL_GAP, 0)
	end
end

local function Take(p, kind, used)
	used[kind] = used[kind] + 1
	local s = p.pools[kind][used[kind]]
	if not s then
		s = p:CreateFontString(nil, "OVERLAY", FONTS[kind])
		s:SetJustifyH((kind == "head" or kind == "label") and "LEFT" or "RIGHT")
		if kind == "head" then s:SetWidth(PANEL_W - 2 * PAD) end
		if kind == "c" then s:SetWidth(COL_C) end
		if kind == "s" then s:SetWidth(COL_S) end
		if kind == "g" then s:SetWidth(COL_G) end
		p.pools[kind][used[kind]] = s
	end
	s:ClearAllPoints()
	s:Show()
	return s
end

-- Puts a price into the Sell frame's price field, as a click on a list row
-- does; the row picked before no longer matches, so it is let go. Posting
-- stays your own click on Create Auction.
local function SetPrice(owner, amount)
	if not (owner and owner:IsShown() and amount and amount > 0) then return end
	local l
	if owner == sell then
		l = sell:GetItemSellList()
	elseif owner.GetCommoditiesSellList then
		l = owner:GetCommoditiesSellList()
	end
	if l and l.SetSelectedEntry then l:SetSelectedEntry(nil) end
	if owner.ClearSearchResultPrice then owner:ClearSearchResultPrice() end
	owner.PriceInput:SetAmount(amount)
	owner:UpdatePostState()
end

-- The price put in for you: one step under the median, as the Median button
-- (user, 2026-12-08), once per item put in, when all its auctions are in;
-- your own changes after that stay. auto[owner]: done for the item in it.
local auto = {}
local function ItemIDOf(owner)
	local loc = owner.GetItem and owner:GetItem()
	if loc and C_Item and C_Item.DoesItemExist and C_Item.DoesItemExist(loc) then
		return C_Item.GetItemID(loc)
	end
end
-- Which price is put in (user, 2026-12-09): one step under the median (as
-- before), the lowest, or one step under the lowest (as the Min button: the
-- lowest itself when it is yours); and the median itself (user, 2026-12-15).
-- Listed from the cheapest up. For the whole account:
-- AuctionHouseAssistantGlobal.ahPriceMode. Chosen with the radio buttons under the
-- panel.
local MODES = {
	{ "underLow", "Lowest, a step under" },
	{ "low", "Lowest" },
	{ "median", "Median, a step under" },
	{ "atMedian", "Median" },
}
local function PriceMode()
	local m = type(AuctionHouseAssistantGlobal) == "table" and AuctionHouseAssistantGlobal.ahPriceMode
	for _, mode in ipairs(MODES) do
		if mode[1] == m then return m end
	end
	return "median"
end

-- low: the lowest that is not a dump (as the panel's "Lowest"); lowOwn: it
-- is yours. Without a lowest: by the median.
local function AutoPrice(owner, full, itemID, median, low, lowOwn)
	if auto[owner] or not (full and itemID and median and median > 0) then return end
	-- Results of the item in the frame, not of the one before it.
	if ItemIDOf(owner) ~= itemID then return end
	auto[owner] = true
	local mode, v = PriceMode(), nil
	if low and low > 0 and mode == "low" then
		v = low
	elseif low and low > 0 and mode == "underLow" then
		v = lowOwn and low or Under(low)
	elseif mode == "atMedian" then
		-- whole silver where the auction house takes no copper
		v = median - median % Step()
		if v <= 0 then v = median end
	else
		v = Under(median)
	end
	if owner.PriceInput:GetAmount() ~= v then SetPrice(owner, v) end
end

-- A button holds the sum only, its coins in the same three columns as the
-- rows above it, so they stand one under another; its name ("Min") is a
-- label on the left like the rows' (user, 2026-12-07).
-- As wide as its coins (user, 2026-12-07): the gold column only when a
-- price has gold; both buttons the same width.
local BTN_H, BTN_INSET = 22, 6
local function PanelButton(p, i)
	local b = p.buttons[i]
	if b then return b end
	b = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
	b:SetHeight(BTN_H)
	b:SetText("")
	-- The button's right edge sits BTN_INSET right of the copper column, so
	-- the coins inside it line up with the rows' coins.
	local function Col(w, right)
		local s = b:CreateFontString(nil, "OVERLAY", NUM_FONT)
		s:SetWidth(w)
		s:SetJustifyH("RIGHT")
		s:SetPoint("RIGHT", b, "RIGHT", right, 0)
		return s
	end
	b.c = Col(COL_C, -BTN_INSET)
	b.s = Col(COL_S, -BTN_INSET - COL_C)
	b.g = Col(COL_G, -BTN_INSET - COL_C - COL_S)
	b:SetScript("OnClick", function(self)
		local ok, err = pcall(SetPrice, p.owner, self.price)
		if not ok then Report("AuctionSell price", err) end
	end)
	p.buttons[i] = b
	return b
end

-- entries: { head = text } | { label = text, money = copper }
--        | { label = text, value = text } | { button = "Min", price = copper }
--        | { gap = true } (between groups) | { gap = pixels }
--        | { section = i }: group i starts level with its chart;
--        a row may carry color = { r, g, b }.
-- entries.layout: Layout()'s answer, the same the chart beside goes by.
-- Every button in the panel is as wide as the widest needs.
-- Shows the panel for the Sell frame "owner"; no entries: hidden.
local Divider -- below, with the history
local SPREAD_MAX = 12 -- most pixels added between two rows
local SPREAD_MARGIN = 8 -- kept clear above the line under a group
local function ShowPanel(owner, entries)
	local p = Panel()
	if not (owner and owner:IsShown() and entries and #entries > 0) then
		if p.owner == owner then p.shell:Hide() end
		return
	end
	p.owner = owner
	local width = COL_S + COL_C + 2 * BTN_INSET
	for _, e in ipairs(entries) do
		if e.button and e.price >= 10000 then width = width + COL_G break end
	end
	local layout = entries.layout
	local used, nButtons, y, section, sec
	-- extra: per section, pixels added between its rows.
	local function Lay(extra)
		used = { head = 0, label = 0, value = 0, g = 0, s = 0, c = 0 }
		nButtons, y, section, sec = 0, -PAD, 0, {}
		for _, e in ipairs(entries) do
			if e.section then
				-- Down to its chart's heading; if the group above runs past it,
				-- just a gap.
				local top = layout and layout.tops[e.section]
				if top and y > top then y = top else y = y - GROUP_GAP end
				section = e.section
				sec[section] = { rows = 0 }
			elseif e.gap then
				y = y - (e.gap == true and GROUP_GAP or e.gap)
			else
				-- A row (heading, sums, button): the section's extra space
				-- before every row but its first.
				local st = sec[section]
				if st then
					if st.rows > 0 then y = y - (extra[section] or 0) end
					st.rows = st.rows + 1
				end
			end
			if e.section or e.gap then
				-- done above
			elseif e.button then
				nButtons = nButtons + 1
				local btn = PanelButton(p, nButtons)
				btn:ClearAllPoints()
				btn:SetPoint("TOPRIGHT", -PAD + BTN_INSET, y)
				btn:SetWidth(width)
				local g, s, c = CoinParts(e.price)
				btn.g:SetText(g or "")
				btn.s:SetText(s or "")
				btn.c:SetText(c)
				btn.price = e.price
				btn:Show()
				local l = Take(p, "label", used)
				l:SetPoint("LEFT", p, "TOPLEFT", PAD, y - BTN_H / 2)
				l:SetText(e.button)
				l:SetTextColor(1, 1, 1)
				y = y - BTN_H - ROW_GAP
			elseif e.head then
				local s = Take(p, "head", used)
				s:SetPoint("TOPLEFT", PAD, y)
				s:SetText(e.head)
				y = y - s:GetStringHeight() - ROW_GAP
			else
				local r, g, b = 1, 1, 1
				if e.color then r, g, b = e.color[1], e.color[2], e.color[3] end
				local l = Take(p, "label", used)
				l:SetPoint("TOPLEFT", PAD, y)
				l:SetText(e.label)
				l:SetTextColor(r, g, b)
				local h = l:GetStringHeight()
				if e.money then
					local parts = { CoinParts(e.money) } -- gold, silver, copper
					local right = -PAD
					for i, kind in ipairs({ "c", "s", "g" }) do
						local text = parts[4 - i]
						if text then
							local s = Take(p, kind, used)
							s:SetPoint("TOPRIGHT", right, y)
							s:SetText(text)
							s:SetTextColor(r, g, b)
							h = math.max(h, s:GetStringHeight())
						end
						right = right - (kind == "c" and COL_C or COL_S)
					end
				else
					local v = Take(p, "value", used)
					v:SetPoint("TOPRIGHT", -PAD, y)
					v:SetText(e.value or "")
					v:SetTextColor(r, g, b)
					h = math.max(h, v:GetStringHeight())
				end
				y = y - h - ROW_GAP
			end
			if sec[section] then sec[section].finish = y end
		end
	end
	Lay({})
	-- Each group spread over its half (user, 2026-12-08: no empty space):
	-- the room left between its last row and the line under it (or the
	-- panel's bottom) shared out between its rows, at most SPREAD_MAX each,
	-- so the buttons stay near their prices.
	if layout then
		local extra = {}
		local bottom = -(InsetHeight() - PAD)
		for i, st in pairs(sec) do
			local limit = layout.dividers[i] and (layout.dividers[i] + SPREAD_MARGIN) or bottom
			if st.rows > 1 and st.finish and st.finish > limit then
				extra[i] = math.min(SPREAD_MAX, math.floor((st.finish - limit) / (st.rows - 1)))
			end
		end
		if next(extra) then Lay(extra) end
	end
	for i = nButtons + 1, #p.buttons do p.buttons[i]:Hide() end
	for kind, pool in pairs(p.pools) do
		for i = used[kind] + 1, #pool do pool[i]:Hide() end
	end
	Divider(p, layout and layout.dividers)
	p.shell:Show()
end

-- ------------------------------------------------------------ gear: exact or not
-- Result indices of the current list, split; on = shown split (gear only).
local view = { on = false, gear = false, full = true, n = -1, exact = {}, other = {} }
-- The list row with the gold line on its top: the first other variant, when
-- there are both exact ones and others. No row of its own, no text in it
-- (user, 2026-12-07): the counts are in the panel.
local lineIndex
-- Buyouts only (an auction with a bid alone is not a price anyone paid), sorted.
local exactP, otherP, allP = {}, {}, {}
-- Prices at which one of your own auctions is listed: not undercut (price -> true).
local exactOwn, otherOwn, allOwn = {}, {}, {}

local function NameOf(link)
	return link and link:match("|h%[(.-)%]|h")
end

-- The item in the Sell slot. After a post the slot is empty but the game
-- keeps listing the item just sold: the last one stays.
local lastTarget
local function Target()
	local loc = sell and sell.itemLocation
	if loc and C_Item.DoesItemExist(loc) then
		local key = C_AuctionHouse.GetItemKeyFromItem(loc)
		lastTarget = {
			itemID = C_Item.GetItemID(loc),
			name = NameOf(C_Item.GetItemLink(loc)),
			level = C_Item.GetCurrentItemLevel(loc),
			suffix = key and key.itemSuffix or 0,
		}
	elseif not (sell and sell.listDisplayedItemKey) then
		lastTarget = nil
	end
	return lastTarget
end

-- The list's search key, for gear only: the game drops level and suffix from
-- it so that every variant comes back.
local function GearKey()
	local key = sell and sell.listDisplayedItemKey
	if not key or key.itemLevel ~= 0 or (key.itemSuffix or 0) ~= 0 or (key.battlePetSpeciesID or 0) ~= 0 then
		return nil
	end
	local info = C_AuctionHouse.GetItemKeyInfo(key)
	return info and info.isEquipment and key or nil
end

local function Same(r, t)
	if not (r and r.itemKey) or r.itemKey.itemLevel ~= t.level then return false end
	local name = NameOf(r.itemLink)
	if name and t.name then return name == t.name end
	return (r.itemKey.itemSuffix or 0) == t.suffix
end

-- Prices of every item listed in the item Sell frame; the split for gear.
local function Build()
	view.on, view.gear, view.full, view.n, lineIndex = false, false, true, -1, nil
	wipe(view.exact)
	wipe(view.other)
	wipe(exactP)
	wipe(otherP)
	wipe(allP)
	wipe(exactOwn)
	wipe(otherOwn)
	wipe(allOwn)
	local key = sell and sell.listDisplayedItemKey
	if not key then return end
	local t = GearKey() and Target()
	local gear = t and t.itemID == key.itemID or false
	local n = C_AuctionHouse.GetNumItemSearchResults(key)
	view.n, view.gear = n, gear
	view.full = C_AuctionHouse.HasFullItemSearchResults(key)
	for i = 1, n do
		local r = C_AuctionHouse.GetItemSearchResultInfo(key, i)
		local exact = gear and Same(r, t)
		if gear then
			local into = exact and view.exact or view.other
			into[#into + 1] = i
		end
		local price = r and r.buyoutAmount
		if price and price > 0 then
			local own = r.containsOwnerItem or nil
			allP[#allP + 1] = price
			allOwn[price] = allOwn[price] or own
			if exact then
				exactP[#exactP + 1] = price
				exactOwn[price] = exactOwn[price] or own
			elseif gear then
				otherP[#otherP + 1] = price
				otherOwn[price] = otherOwn[price] or own
			end
		end
	end
	table.sort(exactP)
	table.sort(otherP)
	table.sort(allP)
	-- Split only when both groups are there: else the game's order is the same.
	if not gear or #view.exact == 0 or #view.other == 0 then return end
	view.on = true
	lineIndex = #view.exact + 1
end

local reported = false
local function SafeBuild()
	local ok, err = pcall(Build)
	if not ok then
		view.on = false
		if not reported then
			reported = true
			Report("AuctionSell", err)
		end
	end
end

-- ------------------------------------------------------------ the list's data
local function NumEntries()
	SafeBuild()
	if not view.on then return origNum() end
	return view.n
end

local function GetEntry(i)
	local key = GearKey()
	if key and C_AuctionHouse.GetNumItemSearchResults(key) ~= view.n then SafeBuild() end
	if not (view.on and key) then return origGet(i) end
	local nExact = #view.exact
	local idx = i <= nExact and view.exact[i] or view.other[i - nExact]
	return idx and C_AuctionHouse.GetItemSearchResultInfo(key, idx) or nil
end

-- The lowest that is not a dump, as the panel's Min goes by: of the exact
-- ones, else of the other variants.
local function GearLow()
	local low
	if exactP[1] then
		low = NormalLow(exactP)
	end
	if not low and otherP[1] then
		low = NormalLow(otherP)
	end
	return low
end

-- The price the game puts in for you, gear: the auction at that lowest, the
-- exact ones first (user, 2026-12-08: it took a dump). Else the game's pick.
local function BestEntry(self)
	SafeBuild()
	local key = GearKey()
	local target = view.gear and key and GearLow()
	if target then
		for _, group in ipairs({ view.exact, view.other }) do
			for _, idx in ipairs(group) do
				local r = C_AuctionHouse.GetItemSearchResultInfo(key, idx)
				if r and r.buyoutAmount == target then return r end
			end
		end
	end
	return origBest(self)
end

-- The gold line on top of the first other variant. By index, so it does not
-- depend on the order the row's other callbacks run in.
local function MarkRow(_, frame, elementData)
	local on = view.on and elementData == lineIndex
	local line = frame.jdaaDivider
	if not line then
		if not on then return end
		line = frame:CreateTexture(nil, "OVERLAY")
		line:SetColorTexture(1, 0.82, 0, 0.85)
		line:SetHeight(2)
		frame.jdaaDivider = line
	end
	line:ClearAllPoints()
	if on then
		line:SetPoint("TOPLEFT", 4, 1)
		line:SetPoint("TOPRIGHT", -4, 1)
	end
	line:SetShown(on)
end

local function Wrap()
	if wrapped or not sell.itemSellListIsInitialized then return end
	wrapped = true
	origGet, origNum = list.getEntry, list.getNumEntries
	list:SetDataProvider(list.searchStartedFunc, GetEntry, NumEntries, list.hasFullResultsFunc)
	list:DirtyScrollFrame()
end

-- ------------------------------------------------------------ the summaries
local RED = { 1, 0.25, 0.25 }

-- A group: "Exactly like yours: 4", then Lowest and Median, the sums one
-- under another. The few cheapest far under the rest (dumps, NormalLow) get
-- a red row of their own, and Lowest is then the first one above them (user, 2026-12-07).
-- Then, for that group alone (user, 2026-12-08): your price against its
-- lowest, and its own pair of buttons. Min: one step under the lowest, or
-- the same price when that auction is yours (no undercutting yourself).
-- Median: one step under the median.
local function Group(e, head, prices, own, median, price)
	e[#e + 1] = { head = head }
	if not prices[1] then return end
	local low, dumps = NormalLow(prices)
	if dumps > 0 then
		e[#e + 1] = { label = ("Dumps: %d"):format(dumps), money = prices[1], color = RED }
	end
	if low then
		e[#e + 1] = { label = dumps > 0 and "Lowest normal" or "Lowest", money = low }
	end
	if median then
		e[#e + 1] = { label = "Median", money = median }
	end
	local v = Versus(price, low)
	if v then
		e[#e + 1] = { label = "Yours vs lowest", value = v }
	end
	if low then
		e[#e + 1] = { gap = ROW_GAP }
		e[#e + 1] = { button = "Min", price = own[low] and low or Under(low) }
		if median then
			e[#e + 1] = { button = "Median", price = Under(median) }
		end
	end
	return low, median
end

-- ------------------------------------------------------------ price history
-- Every full look at an item in the Sell tab is kept (user, 2026-12-08):
-- for each group its count, lowest (not a dump) and median, with the time.
-- No expiry. Per realm and faction (each has an auction house of its own),
-- for the whole account. A look within an hour of the last one replaces
-- it, so reopening the tab does not pile up copies.
-- A snapshot: { time, count, lowest, median, count, lowest, median... },
-- false for a price the group did not have.
local REPLACE_WITHIN = 3600 -- seconds

local function HistoryOf(key, create)
	if type(AuctionHouseAssistantGlobal) ~= "table" then
		if not create then return nil end
		AuctionHouseAssistantGlobal = {}
	end
	local all = AuctionHouseAssistantGlobal.ahHistory
	if type(all) ~= "table" then
		if not create then return nil end
		all = {}
		AuctionHouseAssistantGlobal.ahHistory = all
	end
	local house = (GetRealmName() or "?") .. "|" .. (UnitFactionGroup("player") or "?")
	local items = all[house]
	if not items then
		if not create then return nil end
		items = {}
		all[house] = items
	end
	local h = items[key]
	if not h and create then
		h = {}
		items[key] = h
	end
	return h
end

-- groups: { { count, lowest, median }, ... }
local function Record(key, groups)
	local h = HistoryOf(key, true)
	local now = time()
	local snap = { now }
	for _, g in ipairs(groups) do
		snap[#snap + 1] = g[1] or 0
		snap[#snap + 1] = g[2] or false
		snap[#snap + 1] = g[3] or false
	end
	local last = h[#h]
	if last and now - last[1] < REPLACE_WITHIN and #last == #snap then
		h[#h] = snap
	else
		h[#h + 1] = snap
	end
end

-- The chart, right of the panel (user, 2026-12-08): for each group a line
-- for the lowest and one for the median over time, and the count as bars
-- under them. The time axis is real time: looks are as uneven as your
-- visits. Over a point, a tooltip with its date and numbers.
-- Twice as wide as at first, for more points (user, 2026-12-08); the
-- price plots share the panel's height (as tall as the auction house).
local PLOT_W = 472
local MIN_CHART_H, BARS_H, DATES_H = 60, 24, 14
local GUTTER = 104 -- right of the plot: the price and count marks, "max"/"min" before them
local HIST_W = PLOT_W + 2 * PAD + GUTTER
local X_PAD, Y_PAD = 6, 6
local MIN_COLOR, MED_COLOR = { 0.25, 1, 0.25 }, { 1, 0.82, 0 }
local BAR_COLOR = { 0.6, 0.6, 0.6, 0.7 }
local SMALL = "GameFontHighlightSmall"
local DATE_FMT = "%d.%m %H:%M"
local hist

local function MoneyText(c)
	local g, s, k = CoinParts(c)
	return (g and g .. " " or "") .. (s and s .. " " or "") .. k
end

local function Pooled(pool, i, make)
	local o = pool[i]
	if not o then
		o = make()
		pool[i] = o
	end
	o:Show()
	return o
end

local function HideFrom(pool, i)
	for k = i, #pool do pool[k]:Hide() end
end

local function Grid(f, point)
	local t = f:CreateTexture(nil, "BACKGROUND")
	t:SetColorTexture(1, 1, 1, 0.12)
	t:SetHeight(1)
	t:SetPoint(point .. "LEFT")
	t:SetPoint(point .. "RIGHT")
end

local function Hover(c)
	local h = CreateFrame("Frame", nil, c)
	h:SetPoint("TOPLEFT", c.price)
	h:SetPoint("BOTTOMRIGHT", c.bars)
	h:EnableMouse(true)
	local marker = h:CreateTexture(nil, "OVERLAY")
	marker:SetColorTexture(1, 1, 1, 0.35)
	marker:SetWidth(1)
	marker:Hide()
	local shown
	local function Update(self)
		local xs = c.xs
		if not (xs and xs[1]) then return end
		local x = GetCursorPosition() / self:GetEffectiveScale() - self:GetLeft()
		local best, dist = 1, math.huge
		for i, px in ipairs(xs) do
			local d = math.abs(px - x)
			if d < dist then best, dist = i, d end
		end
		if best == shown then return end
		shown = best
		local s, o = c.snaps[best], c.o
		marker:ClearAllPoints()
		marker:SetPoint("TOP", h, "TOPLEFT", xs[best], 0)
		marker:SetPoint("BOTTOM", h, "BOTTOMLEFT", xs[best], 0)
		marker:Show()
		GameTooltip:SetOwner(self, "ANCHOR_CURSOR")
		GameTooltip:SetText(date(DATE_FMT, s[1]), 1, 1, 1)
		GameTooltip:AddDoubleLine("Count", tostring(s[o + 1] or 0), 0.8, 0.8, 0.8, 1, 1, 1)
		if s[o + 2] then
			GameTooltip:AddDoubleLine("Min", MoneyText(s[o + 2]),
				MIN_COLOR[1], MIN_COLOR[2], MIN_COLOR[3], 1, 1, 1)
		end
		if s[o + 3] then
			GameTooltip:AddDoubleLine("Median", MoneyText(s[o + 3]),
				MED_COLOR[1], MED_COLOR[2], MED_COLOR[3], 1, 1, 1)
		end
		GameTooltip:Show()
	end
	h:SetScript("OnEnter", function(self)
		shown = nil
		self:SetScript("OnUpdate", Update)
	end)
	h:SetScript("OnLeave", function(self)
		self:SetScript("OnUpdate", nil)
		shown = nil
		marker:Hide()
		GameTooltip:Hide()
	end)
	h:SetScript("OnHide", h:GetScript("OnLeave"))
end

-- One layout for both panels (user, 2026-12-08: no empty space, each
-- group's numbers level with its chart, a line between): the groups share
-- the window's height; group i's heading at tops[i], a divider between
-- groups at dividers[i]. The charts' price plots take what is left.
local LINE_H = 14 -- a GameFontNormal heading
local SECTION_GAP = 20 -- between groups, the divider in its middle
local function Layout(n)
	local total = InsetHeight()
	local top = -PAD -- "Price history" is the frame's title
	local per = LINE_H + ROW_GAP + 2 + BARS_H + DATES_H
	local room = total + top - PAD - n * per - (n - 1) * SECTION_GAP
	local L = { ph = math.max(MIN_CHART_H, math.floor(room / n)), tops = {}, dividers = {} }
	local y = top
	for i = 1, n do
		L.tops[i] = y
		y = y - per - L.ph
		if i < n then
			L.dividers[i] = y - SECTION_GAP / 2
			y = y - SECTION_GAP
		end
	end
	return L
end

-- A thin gold line fading out at both ends.
local GOLD, CLEAR = { 1, 0.82, 0, 0.75 }, { 1, 0.82, 0, 0 }
local function Fade(t, a, b)
	t:SetColorTexture(1, 1, 1, 1)
	if CreateColor and t.SetGradient then
		local ok = pcall(t.SetGradient, t, "HORIZONTAL",
			CreateColor(a[1], a[2], a[3], a[4]), CreateColor(b[1], b[2], b[3], b[4]))
		if ok then return end
	end
	if t.SetGradientAlpha then
		t:SetGradientAlpha("HORIZONTAL", a[1], a[2], a[3], a[4], b[1], b[2], b[3], b[4])
	else
		t:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.5)
	end
end

local function NewDivider(parent)
	local d = CreateFrame("Frame", nil, parent)
	d:SetHeight(1)
	local l = d:CreateTexture(nil, "ARTWORK")
	l:SetPoint("TOPLEFT")
	l:SetPoint("BOTTOMRIGHT", d, "BOTTOM")
	local r = d:CreateTexture(nil, "ARTWORK")
	r:SetPoint("TOPLEFT", d, "TOP")
	r:SetPoint("BOTTOMRIGHT")
	Fade(l, CLEAR, GOLD)
	Fade(r, GOLD, CLEAR)
	return d
end

-- The dividers of a panel at these heights; none: hidden.
function Divider(p, ys)
	p.dividers = p.dividers or {}
	local n = 0
	for _, y in ipairs(ys or {}) do
		n = n + 1
		local d = p.dividers[n] or NewDivider(p)
		p.dividers[n] = d
		d:ClearAllPoints()
		d:SetPoint("TOPLEFT", p, "TOPLEFT", PAD, y)
		d:SetPoint("TOPRIGHT", p, "TOPRIGHT", -PAD, y)
		d:Show()
	end
	for i = n + 1, #p.dividers do p.dividers[i]:Hide() end
end

local function NewChart(parent)
	local c = CreateFrame("Frame", nil, parent)
	c:SetWidth(HIST_W - 2 * PAD) -- the height: SizeChart
	c.head = c:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	c.head:SetJustifyH("LEFT")
	c.price = CreateFrame("Frame", nil, c)
	c.price:SetPoint("TOPLEFT")
	c.price:SetWidth(PLOT_W)
	c.bars = CreateFrame("Frame", nil, c)
	c.bars:SetPoint("TOPLEFT", c.price, "BOTTOMLEFT", 0, -2)
	c.bars:SetSize(PLOT_W, BARS_H)
	Grid(c.price, "TOP")
	Grid(c.price, "BOTTOM")
	Grid(c.bars, "BOTTOM")
	local function Label(f, font)
		local s = f:CreateFontString(nil, "OVERLAY", font or SMALL)
		s:SetJustifyH("LEFT")
		return s
	end
	c.hi, c.lo, c.maxN = Label(c), Label(c), Label(c)
	c.maxN:SetTextColor(BAR_COLOR[1], BAR_COLOR[2], BAR_COLOR[3])
	c.from, c.to = Label(c, "GameFontDisableSmall"), Label(c, "GameFontDisableSmall")
	c.from:SetPoint("TOPLEFT", c.bars, "BOTTOMLEFT", 0, -2)
	c.lines, c.dots, c.barTex = {}, {}, {}
	Hover(c)
	return c
end

-- Group gi of the snapshots: its values at o+1 (count), o+2, o+3.
local function DrawChart(c, snaps, gi)
	local o = 1 + (gi - 1) * 3
	local n = #snaps
	c.snaps, c.o, c.xs = snaps, o, {}
	local t1, tn = snaps[1][1], snaps[n][1]
	local function X(t)
		if tn == t1 then return PLOT_W / 2 end
		return X_PAD + (t - t1) / (tn - t1) * (PLOT_W - 2 * X_PAD)
	end
	local lo, hi, maxN = nil, nil, 0
	for i, s in ipairs(snaps) do
		c.xs[i] = X(s[1])
		maxN = math.max(maxN, s[o + 1] or 0)
		for k = 2, 3 do
			local v = s[o + k]
			if v then
				lo = math.min(lo or v, v)
				hi = math.max(hi or v, v)
			end
		end
	end
	local function Y(v)
		if hi == lo then return c.ph / 2 end
		return Y_PAD + (v - lo) / (hi - lo) * (c.ph - 2 * Y_PAD)
	end
	-- Lines: Min, then Median; a gap where the group had no price.
	local nl, nd = 0, 0
	for k, color in ipairs({ MIN_COLOR, MED_COLOR }) do
		local px, py
		for i, s in ipairs(snaps) do
			local v = s[o + 1 + k]
			if v then
				local x, y = c.xs[i], Y(v)
				if px and c.price.CreateLine then
					nl = nl + 1
					local l = Pooled(c.lines, nl, function() return c.price:CreateLine(nil, "ARTWORK") end)
					l:SetThickness(1.5)
					l:SetColorTexture(color[1], color[2], color[3], 1)
					l:SetStartPoint("BOTTOMLEFT", c.price, px, py)
					l:SetEndPoint("BOTTOMLEFT", c.price, x, y)
				end
				nd = nd + 1
				local d = Pooled(c.dots, nd, function() return c.price:CreateTexture(nil, "OVERLAY") end)
				d:SetSize(4, 4)
				d:SetColorTexture(color[1], color[2], color[3], 1)
				d:ClearAllPoints()
				d:SetPoint("CENTER", c.price, "BOTTOMLEFT", x, y)
				px, py = x, y
			else
				px = nil
			end
		end
	end
	HideFrom(c.lines, nl + 1)
	HideFrom(c.dots, nd + 1)
	-- Count bars, the tallest at the strip's full height.
	local nb = 0
	local bw = math.max(2, math.min(8, (PLOT_W - 2 * X_PAD) / n * 0.6))
	for i, s in ipairs(snaps) do
		local count = s[o + 1] or 0
		if count > 0 then
			nb = nb + 1
			local b = Pooled(c.barTex, nb, function() return c.bars:CreateTexture(nil, "ARTWORK") end)
			b:SetColorTexture(BAR_COLOR[1], BAR_COLOR[2], BAR_COLOR[3], BAR_COLOR[4])
			b:SetSize(bw, math.max(1, count / maxN * (BARS_H - 2)))
			b:ClearAllPoints()
			b:SetPoint("BOTTOM", c.bars, "BOTTOMLEFT", c.xs[i], 0)
		end
	end
	HideFrom(c.barTex, nb + 1)
	-- Marks in the gutter, level with what they mark: the scale, the highest
	-- and lowest price of every look and the most on sale, said so (user,
	-- 2026-12-08: read as averages).
	local TAG = "|cff999999%s|r "
	c.hi:ClearAllPoints()
	c.lo:ClearAllPoints()
	if hi then
		c.hi:SetPoint("LEFT", c.price, "BOTTOMRIGHT", 6, Y(hi))
		c.hi:SetText((lo < hi and TAG:format("max") or "") .. MoneyText(hi))
		c.hi:Show()
		if lo < hi then
			c.lo:SetPoint("LEFT", c.price, "BOTTOMRIGHT", 6, Y(lo))
			c.lo:SetText(TAG:format("min") .. MoneyText(lo))
			c.lo:Show()
		else
			c.lo:Hide()
		end
	else
		c.hi:Hide()
		c.lo:Hide()
	end
	c.maxN:ClearAllPoints()
	-- On the strip's bottom line: at its top it ran into the lowest price
	-- mark (user, 2026-12-08).
	c.maxN:SetPoint("BOTTOMLEFT", c.bars, "BOTTOMRIGHT", 6, 1)
	c.maxN:SetText(maxN > 0 and (TAG:format("max") .. maxN) or "")
	-- The time axis: the first and last look at the plot's ends; one look:
	-- its date under its point, in the middle (user, 2026-12-08: at the
	-- right end it read as one of the scale's marks).
	c.from:SetText(n > 1 and date(DATE_FMT, t1) or "")
	c.to:SetText(date(DATE_FMT, tn))
	c.to:ClearAllPoints()
	if n > 1 then
		c.to:SetPoint("TOPRIGHT", c.bars, "BOTTOMRIGHT", 0, -2)
	else
		c.to:SetPoint("TOP", c.bars, "BOTTOMLEFT", c.xs[1], -2)
	end
end

local function HistPanel()
	if hist then return hist end
	hist = CreateFrame("Frame", nil, AuctionHouseFrame)
	Shell(hist, Panel(), HIST_W, "Price history") -- hides with the panel
	-- On the first group's heading line, at the right.
	hist.legend = hist:CreateFontString(nil, "OVERLAY", SMALL)
	hist.legend:SetText("|cff40ff40Min|r   |cffffd100Median|r   |cff999999Count|r")
	hist.charts = {}
	return hist
end

-- names: one heading per chart; idx: the group each chart shows in the
-- snapshots (default: in order). No history: hidden.
local function ShowHistory(key, names, idx)
	local h = key and HistoryOf(key)
	if not (h and h[1] and names) then
		if hist then hist.shell:Hide() end
		return
	end
	local p = HistPanel()
	p.shell.title:SetText(("Price history: %d %s"):format(#h, #h == 1 and "look" or "looks"))
	local L = Layout(#names)
	p.legend:ClearAllPoints()
	p.legend:SetPoint("TOPRIGHT", p, "TOPRIGHT", -PAD, L.tops[1] - 1)
	for gi, name in ipairs(names) do
		local c = p.charts[gi] or NewChart(p)
		p.charts[gi] = c
		c.head:SetText(name)
		c.head:ClearAllPoints()
		c.head:SetPoint("TOPLEFT", p, "TOPLEFT", PAD, L.tops[gi])
		c.ph = L.ph
		c.price:SetHeight(L.ph)
		c:SetHeight(L.ph + 2 + BARS_H + DATES_H)
		c:ClearAllPoints()
		c:SetPoint("TOPLEFT", p, "TOPLEFT", PAD, L.tops[gi] - LINE_H - ROW_GAP)
		DrawChart(c, h, idx and idx[gi] or gi)
		c:Show()
	end
	for gi = #names + 1, #p.charts do p.charts[gi]:Hide() end
	Divider(p, L.dividers)
	p.shell:Show()
end

local function ItemLabel()
	if not sell.listDisplayedItemKey then ShowPanel(sell) return end
	SafeBuild()
	local more = view.full and "" or "+"
	local price = sell.PriceInput:GetAmount()
	local e = {}
	local key, names, groups, idx, autoMedian, autoLow, autoLowOwn
	if view.gear then
		local eLow, eMedian, oLow, oMedian
		local hasE, hasO = #view.exact > 0, #view.other > 0
		-- Only one of the two: that one alone, both panels half as tall.
		local both = hasE and hasO
		SetHalf(not both)
		-- Each group level with its chart, a line between (user,
		-- 2026-12-08); with no history yet, the same places.
		e.layout = Layout(both and 2 or 1)
		e[#e + 1] = { section = 1 }
		if hasE then
			eLow, eMedian = Group(e, ("Exactly like yours: %d"):format(#view.exact),
				exactP, exactOwn, MedianOf(exactP), price)
		elseif not hasO then
			e[#e + 1] = { head = "None exactly like yours" }
		end
		if hasO then
			if both then e[#e + 1] = { section = 2 } end
			oLow, oMedian = Group(e, ("Other variants: %d%s"):format(#view.other, more),
				otherP, otherOwn, MedianOf(otherP), price)
		end
		local t = Target()
		if t then
			-- The exact item: its name carries the suffix ("of Spirit").
			key = ("g:%d:%s:%d"):format(t.itemID or 0, t.name or "", t.level or 0)
			groups = { { #view.exact, eLow, eMedian }, { #view.other, oLow, oMedian } }
			-- The median of the exact ones, else of the other variants; the
			-- lowest likewise.
			autoMedian = eMedian or oMedian
			if eMedian then
				autoLow, autoLowOwn = eLow, eLow and exactOwn[eLow]
			else
				autoLow, autoLowOwn = oLow, oLow and otherOwn[oLow]
			end
			if both then
				names = { "Exactly like yours", "Other variants" }
			elseif hasO then
				names, idx = { "Other variants" }, { 2 }
			else
				names, idx = { "Exactly like yours" }, { 1 }
			end
		end
	else
		SetHalf(true)
		local low, median
		if allP[1] then
			low, median = Group(e, ("On sale: %d%s"):format(#allP, more), allP, allOwn,
				MedianOf(allP), price)
		elseif view.full and view.n == 0 then
			e[1] = { head = "Nobody sells it now" }
		end
		key = "i:" .. sell.listDisplayedItemKey.itemID
		names = { "On sale" }
		groups = { { #allP, low, median } }
		autoMedian, autoLow, autoLowOwn = median, low, low and allOwn[low]
	end
	if key and view.full then Record(key, groups) end
	ShowPanel(sell, e)
	ShowHistory(key, names, idx)
	-- Last: putting the price in shows the panel again with it.
	AutoPrice(sell, view.full, sell.listDisplayedItemKey.itemID, autoMedian, autoLow, autoLowOwn)
end

-- Stacks: every item counts, so a stack of 12 weighs as 12 auctions of one.
local function CommodityLabel()
	local cList = cSell.GetCommoditiesSellList and cSell:GetCommoditiesSellList()
	local itemID = cList and cList.itemID
	if not itemID then ShowPanel(cSell) return end
	local rows, units = {}, 0
	for i = 1, C_AuctionHouse.GetNumCommoditySearchResults(itemID) do
		local r = C_AuctionHouse.GetCommoditySearchResultInfo(itemID, i)
		if r and r.unitPrice and r.unitPrice > 0 and (r.quantity or 0) > 0 then
			rows[#rows + 1] = r
			units = units + r.quantity
		end
	end
	local full = C_AuctionHouse.HasFullCommoditySearchResults(itemID)
	local key, names = "c:" .. itemID, { "On sale, price each" }
	SetHalf(true) -- one group: half as tall
	if units == 0 then
		if full then Record(key, { { 0 } }) end
		ShowPanel(cSell, full and { { head = "Nobody sells it now" } } or nil)
		ShowHistory(key, names)
		return
	end
	table.sort(rows, function(a, b) return a.unitPrice < b.unitPrice end)
	local prices, own = {}, {}
	for i, r in ipairs(rows) do
		prices[i] = r.unitPrice
		if r.containsOwnerItem then own[r.unitPrice] = true end
	end
	local function UnitAt(k)
		local seen = 0
		for _, r in ipairs(rows) do
			seen = seen + r.quantity
			if seen >= k then return r.unitPrice end
		end
	end
	local median
	if units % 2 == 1 then
		median = UnitAt((units + 1) / 2)
	else
		median = math.floor((UnitAt(units / 2) + UnitAt(units / 2 + 1)) / 2 + 0.5)
	end
	local e = {}
	local low = Group(e, ("On sale: %d%s, price each"):format(units, full and "" or "+"),
		prices, own, median, cSell.PriceInput:GetAmount())
	if full then Record(key, { { units, low, median } }) end
	ShowPanel(cSell, e)
	ShowHistory(key, names)
	AutoPrice(cSell, full, itemID, median, low, low and own[low])
end

local function Safely(step, fn)
	return function()
		local ok, err = pcall(fn)
		if not ok then Report(step, err) end
	end
end
local SafeItemLabel = Safely("AuctionSell label", ItemLabel)
local SafeCommodityLabel = Safely("AuctionSell stacks", CommodityLabel)

-- The choice of price put in (PriceMode), right in the Sell tab (user,
-- 2026-12-09): a small frame under the panel, one radio button a line.
-- A new choice puts the price in again for the item in the frame.
local modeBox
local function ModeBox()
	if modeBox then return modeBox end
	local shell = Panel().shell
	local box = ns.AHShell(shell, "Price put in", Rock())
	box:SetPoint("TOPLEFT", shell, "BOTTOMLEFT", 0, 2)
	box:SetPoint("TOPRIGHT", shell, "BOTTOMRIGHT", 0, 2)
	local inner = CreateFrame("Frame", nil, box)
	ns.AHInset(inner, box, Rock())
	box.radios = {}
	local LINE = 20
	for i, mode in ipairs(MODES) do
		local ok, r = pcall(CreateFrame, "CheckButton", nil, inner, "UIRadioButtonTemplate")
		if not ok then r = CreateFrame("CheckButton", nil, inner, "UICheckButtonTemplate") end
		r:SetSize(16, 16)
		r:SetPoint("TOPLEFT", inner, "TOPLEFT", 6, -6 - (i - 1) * LINE)
		local t = inner:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		t:SetPoint("LEFT", r, "RIGHT", 4, 0)
		t:SetText(mode[2])
		if r.text then r.text:SetText("") end
		if r.Text then r.Text:SetText("") end
		r.mode = mode[1]
		r:SetScript("OnClick", function(self)
			if type(AuctionHouseAssistantGlobal) ~= "table" then AuctionHouseAssistantGlobal = {} end
			AuctionHouseAssistantGlobal.ahPriceMode = self.mode
			for _, o in ipairs(box.radios) do o:SetChecked(o.mode == self.mode) end
			auto[sell] = nil
			if cSell then auto[cSell] = nil end
			if sell and sell:IsShown() then SafeItemLabel() end
			if cSell and cSell:IsShown() then SafeCommodityLabel() end
		end)
		box.radios[i] = r
	end
	box:SetHeight(ns.SHELL_T + ns.SHELL_B + 12 + #MODES * LINE)
	box:SetScript("OnShow", function(self)
		local m = PriceMode()
		for _, o in ipairs(self.radios) do o:SetChecked(o.mode == m) end
	end)
	modeBox = box
	return box
end

-- ------------------------------------------------------------ setup
local ev = CreateFrame("Frame")

local function Setup()
	if sell or not (AuctionHouseFrame and AuctionHouseFrame.ItemSellFrame) then return end
	sell = AuctionHouseFrame.ItemSellFrame
	list = sell:GetItemSellList()
	if not (list and list.SetDataProvider and list.ScrollBox and sell.GetBestEntry and sell.PostButton) then
		sell = nil
		return
	end
	hooksecurefunc(sell, "InitializeItemSellList", Wrap)
	Wrap()
	origBest = sell.GetBestEntry
	sell.GetBestEntry = BestEntry
	-- Not iterateExisting: that passes (frame, elementData) without the owner.
	-- Wrap's DirtyScrollFrame sets up every row again anyway.
	ScrollUtil.AddInitializedFrameCallback(list.ScrollBox, MarkRow, ev, false)
	-- Another item put in: its price put in again (AutoPrice). Before the
	-- label's hook, so the label sees it.
	hooksecurefunc(sell, "SetItem", function() auto[sell] = nil end)
	do
		local ok, err = pcall(ModeBox)
		if not ok then Report("AuctionSell price choice", err) end
	end
	-- Price typed, quantity or duration changed, another item put in.
	hooksecurefunc(sell, "UpdatePostState", SafeItemLabel)
	hooksecurefunc(sell, "SetItem", SafeItemLabel)
	-- The panel goes with its Sell frame (another tab, the window closed).
	sell:HookScript("OnShow", SafeItemLabel)
	sell:HookScript("OnHide", function() ShowPanel(sell) end)
	ev:RegisterEvent("ITEM_SEARCH_RESULTS_UPDATED")
	ev:RegisterEvent("ITEM_SEARCH_RESULTS_ADDED")

	cSell = AuctionHouseFrame.CommoditiesSellFrame
	if cSell and cSell.PostButton and cSell.PriceInput then
		hooksecurefunc(cSell, "SetItem", function() auto[cSell] = nil end)
		hooksecurefunc(cSell, "UpdatePostState", SafeCommodityLabel)
		hooksecurefunc(cSell, "SetItem", SafeCommodityLabel)
		cSell:HookScript("OnShow", SafeCommodityLabel)
		cSell:HookScript("OnHide", function() ShowPanel(cSell) end)
		ev:RegisterEvent("COMMODITY_SEARCH_RESULTS_UPDATED")
		ev:RegisterEvent("COMMODITY_SEARCH_RESULTS_RECEIVED")
		ev:RegisterEvent("COMMODITY_SEARCH_RESULTS_ADDED")
	else
		cSell = nil
	end
end

-- The game pages in more auctions only as you scroll: the exact ones, and
-- the prices the median needs, can be further down, so the rest comes in at
-- once (up to MAX_RESULTS rows).
local function PageItems()
	local key = sell.listDisplayedItemKey
	if key and not C_AuctionHouse.HasFullItemSearchResults(key)
		and C_AuctionHouse.GetNumItemSearchResults(key) < MAX_RESULTS then
		C_AuctionHouse.RequestMoreItemSearchResults(key)
	end
end

local function PageCommodities()
	local cList = cSell:GetCommoditiesSellList()
	local itemID = cList and cList.itemID
	if itemID and not C_AuctionHouse.HasFullCommoditySearchResults(itemID)
		and C_AuctionHouse.GetNumCommoditySearchResults(itemID) < MAX_RESULTS then
		C_AuctionHouse.RequestMoreCommoditySearchResults(itemID)
	end
end

ev:SetScript("OnEvent", function(_, event, name)
	if event == "ADDON_LOADED" then
		if name == "Blizzard_AuctionHouseUI" then
			local ok, err = pcall(Setup)
			if not ok then Report("AuctionSell setup", err) end
		end
		return
	end
	if event:find("^ITEM_SEARCH") then
		if sell and sell:IsShown() then
			local ok, err = pcall(PageItems)
			if not ok then Report("AuctionSell paging", err) end
			SafeItemLabel()
		end
	elseif cSell and cSell:IsShown() then
		local ok, err = pcall(PageCommodities)
		if not ok then Report("AuctionSell paging", err) end
		SafeCommodityLabel()
	end
end)

ev:RegisterEvent("ADDON_LOADED")
local loaded = C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded("Blizzard_AuctionHouseUI")
if loaded then
	local ok, err = pcall(Setup)
	if not ok then Report("AuctionSell setup", err) end
end
