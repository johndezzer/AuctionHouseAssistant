-- Market moves from Auctionator's price history (user, 2026-12-08).
--  * Bags: an item whose auction price moved by PRICE_MOVE or more gets an
--    arrow in its slot's corner (Bag Assistant calls AuctionHouseAssistant_MarketMark), green up,
--    red down.
--  * Item tooltips: one line with that move, e.g. "Demand rising: price
--    +40%, supply -35% in 9 days".
--  * After an Auctionator scan: one chat line with how many items rose and
--    fell; /market opens the list of them, whether you have them or not.
-- What Auctionator keeps (its code, version 358): per item and day, the
-- lowest buyout seen and the quantity on sale (items: a stack of 20 is 20);
-- 21 days by default, only days you scanned. It sees no sales, so demand is
-- read from supply and price: price up and supply down, demand rising; price
-- down and supply up, demand falling; both the same way, no verdict, the
-- numbers only. One cheap auction moves a day's lowest, so the last 2
-- scanned days are set against the median of up to 7 before them, and a
-- move counts only if both of the last days show it (user, 2026-12-16:
-- "+10000%" from a thin item whose 1-silver lot was gone one day).
-- The history is in Auctionator.Database, not in its public API (that has
-- prices only): every read is guarded, and if Auctionator changes it, all of
-- this stays quiet.
local _, ns = ...
if ns.off then return end -- the old addon is on (Guard.lua)
-- Run once the saved settings are read, not at all while turned off (Guard.lua).
ns.Run(function()

local CALLER = "AuctionHouseAssistant"
local PRICE_MOVE = 0.25 -- the X: a price move this big is marked
local SUPPLY_MOVE = 0.20 -- a supply move this big counts as one
local RECENT_DAYS, BASE_DAYS, MIN_BASE = 2, 7, 2
-- 4 days in all, the last 2 against at least 2 before them (user,
-- 2026-12-08: 6 was too long to wait; one day of base let an item in on a
-- single look).
local MIN_DAYS = RECENT_DAYS + MIN_BASE
-- The list leaves out what is too cheap or too rare to mean much.
local LIST_MIN_PRICE = 1000 -- copper: 10 silver
local LIST_MIN_SUPPLY = 3 -- items on sale, on average
-- No cap on the lists (user, 2026-12-13: "no 100 limit at all"): every item
-- that passes the filters above is in them, the window draws only the rows
-- in view.
local NOTICE_EVERY = 300 -- seconds between chat lines

local function Report(step, err)
	if AuctionHouseAssistant_ReportError then AuctionHouseAssistant_ReportError(step, err) end
end

local function DB()
	local d = Auctionator and Auctionator.Database
	return type(d) == "table" and type(d.db) == "table" and d.db or nil
end

-- ------------------------------------------------------------ the math
local function Avg(list, from, to)
	local sum, n = 0, 0
	for i = from, to do
		local v = list[i]
		if v then
			sum = sum + v
			n = n + 1
		end
	end
	return n > 0 and sum / n or nil
end

-- The middle price of days from..to: one odd day, cheap or dear, does not
-- move it (user, 2026-12-16; it was a mean weighed by supply, and a day of
-- 1 copper took the base with it).
local function Median(list, from, to)
	local v = {}
	for i = from, to do
		if list[i] then v[#v + 1] = list[i] end
	end
	local n = #v
	if n == 0 then return nil end
	table.sort(v)
	if n % 2 == 1 then return v[(n + 1) / 2] end
	return (v[n / 2] + v[n / 2 + 1]) / 2
end

-- The lowest and highest price of days from..to.
local function Range(list, from, to)
	local lo, hi
	for i = from, to do
		local v = list[i]
		if v then
			if not lo or v < lo then lo = v end
			if not hi or v > hi then hi = v end
		end
	end
	return lo, hi
end

local function Change(now, base)
	if not (now and base and base > 0) then return nil end
	return (now - base) / base
end

-- Only days of a full scan count (user, 2026-12-08: a day with only a few
-- searches, 86 items against some 75,000 on the others, let items in with
-- +1150% supply: a search sees a few auctions). A full-scan day: one with
-- at least FULL_SHARE as many items as the day with the most. Counted once
-- per scan (OnDBUpdate clears it).
local FULL_SHARE = 0.25
local fullDays
local function FullDays()
	if fullDays then return fullDays end
	local db = DB()
	if not db then return {} end
	local count, most = {}, 0
	for _, entry in pairs(db) do
		if type(entry) == "table" and type(entry.h) == "table" then
			for key in pairs(entry.h) do
				local n = (count[key] or 0) + 1
				count[key] = n
				if n > most then most = n end
			end
		end
	end
	fullDays = {}
	for key, n in pairs(count) do
		if n >= most * FULL_SHARE then fullDays[key] = true end
	end
	return fullDays
end

-- entry: Auctionator's { h = { [day] = price }, l = { ... }, a = { ... } },
-- day a number of days kept as a string. nil: too few days.
local function TrendOf(entry)
	if type(entry) ~= "table" or type(entry.h) ~= "table" then return nil end
	local full = FullDays()
	local days = {}
	for key in pairs(entry.h) do
		local d = tonumber(key)
		if d and full[key] then days[#days + 1] = { d = d, key = key } end
	end
	if #days < MIN_DAYS then return nil end
	table.sort(days, function(a, b) return a.d < b.d end)
	local l = type(entry.l) == "table" and entry.l or {}
	local a = type(entry.a) == "table" and entry.a or nil
	local prices, supply = {}, {}
	-- A day's price: the highest of its lowest buyouts (h), not the lowest
	-- (l): one cheap lot, bought soon, sets l for the whole day; h is what
	-- the cheapest stood at after it (user, 2026-12-08: noise).
	for i, day in ipairs(days) do
		prices[i] = entry.h[day.key] or l[day.key]
		supply[i] = a and a[day.key] or false
	end
	local n = #days
	local r1 = n - RECENT_DAYS + 1
	local b1 = math.max(1, r1 - BASE_DAYS)
	local base = Median(prices, b1, r1 - 1)
	local lo, hi = Range(prices, r1, n)
	-- Up: even the lowest of the last days is up; down: even the highest
	-- is down. The price shown is that one.
	local up, down = Change(lo, base), Change(hi, base)
	if not (up and down) then return nil end
	local sNow = Avg(supply, r1, n)
	local ds = Change(sNow, Avg(supply, b1, r1 - 1))
	-- last: the last scan alone against the base, for Recipe Assistant's grey
	-- numbers where no move is confirmed (user, 2026-12-24)
	local t = { supply = ds, supplyNow = sNow, base = base, span = days[n].d - days[b1].d,
		last = Change(prices[n], base) }
	if up >= PRICE_MOVE then
		t.dir, t.price, t.now = 1, up, lo
		if ds and ds <= -SUPPLY_MOVE then t.verdict = "Demand rising" end
	elseif down <= -PRICE_MOVE then
		t.dir, t.price, t.now = -1, down, hi
		if ds and ds >= SUPPLY_MOVE then t.verdict = "Demand falling" end
	else
		t.now = (lo + hi) / 2
		t.price = Change(t.now, base)
	end
	return t
end

-- Auctionator's keys for an item: gear by suffix ("gr:id:n"), then its id.
-- Its own helper answers at once for a loaded item, later otherwise.
local keyCache = {}
local function KeysFor(link, itemID)
	local basic = itemID and { tostring(itemID) } or {}
	if not link then return basic end
	if keyCache[link] then return keyCache[link] end
	keyCache[link] = basic
	local util = Auctionator and Auctionator.Utilities
	if util and util.DBKeyFromLink then
		pcall(util.DBKeyFromLink, link, function(keys)
			if type(keys) == "table" and keys[1] then keyCache[link] = keys end
		end)
	end
	return keyCache[link]
end

-- Per key, until the next scan; false: none.
local trendCache = {}
local function Trend(link, itemID)
	local db = DB()
	if not db then return nil end
	for _, key in ipairs(KeysFor(link, itemID)) do
		if type(db[key]) == "table" then
			local t = trendCache[key]
			if t == nil then
				local ok, r = pcall(TrendOf, db[key])
				t = ok and r or false
				trendCache[key] = t
			end
			return t or nil
		end
	end
end
ns.marketTrend = Trend
-- For other addons (Recipe Assistant's mob drops; user, 2026-12-13): an
-- item's move by its id, { price, supply, now, dir, verdict, last }, or nil;
-- no dir: no move both of the last scans confirm.
AuctionHouseAssistant_MarketTrend = function(itemID)
	local ok, t = pcall(Trend, nil, itemID)
	return ok and t or nil
end

local function Pct(v)
	return ("%+d%%"):format(math.floor(v * 100 + 0.5))
end

local UP, DOWN = { 0.25, 1, 0.25 }, { 1, 0.25, 0.25 }
local function Hex(c)
	return ("%02x%02x%02x"):format(math.floor(c[1] * 255), math.floor(c[2] * 255), math.floor(c[3] * 255))
end

local function Line(t)
	local head = t.verdict or (t.dir == 1 and "Price up" or "Price down")
	local s = ("|cff%s%s|r: price %s"):format(Hex(t.dir == 1 and UP or DOWN), head, Pct(t.price))
	if t.supply then s = s .. ", supply " .. Pct(t.supply) end
	if t.span > 0 then s = s .. (" in %d days"):format(t.span) end
	return s
end

-- ------------------------------------------------------------ bags
-- label: BagValue's price label of a slot (its holder frame over the
-- button); t: the slot's item, nil to hide. An arrow drawn with two lines in
-- the slot's top right corner, on a dark square.
local ARROW_W, ARROW_H = 14, 12
local function Arrow(label)
	if label.trend then return label.trend end
	local holder = label.holder
	local f = CreateFrame("Frame", nil, holder)
	f:SetSize(ARROW_W, ARROW_H)
	f:SetPoint("TOPRIGHT", holder, "TOPRIGHT", -1, -1)
	local bg = f:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	bg:SetColorTexture(0, 0, 0, 0.65)
	if f.CreateLine then
		f.a = f:CreateLine(nil, "OVERLAY")
		f.b = f:CreateLine(nil, "OVERLAY")
		f.a:SetThickness(2)
		f.b:SetThickness(2)
	end
	f:Hide()
	label.trend = f
	return f
end

ns.marketMark = function(label, item)
	local t = item and label.holder and Trend(item.hyperlink, item.itemID)
	if not (t and t.dir) then
		if label.trend then label.trend:Hide() end
		return
	end
	local f = Arrow(label)
	if not f.a then return end
	local base, tip = 3, ARROW_H - 3
	if t.dir < 0 then base, tip = tip, base end
	local mid = ARROW_W / 2
	f.a:SetStartPoint("BOTTOMLEFT", f, 2, base)
	f.a:SetEndPoint("BOTTOMLEFT", f, mid, tip)
	f.b:SetStartPoint("BOTTOMLEFT", f, mid, tip)
	f.b:SetEndPoint("BOTTOMLEFT", f, ARROW_W - 2, base)
	local c = t.dir == 1 and UP or DOWN
	f.a:SetColorTexture(c[1], c[2], c[3], 1)
	f.b:SetColorTexture(c[1], c[2], c[3], 1)
	f:Show()
end
-- Bag Assistant marks its slots with it.
AuctionHouseAssistant_MarketMark = ns.marketMark

-- ------------------------------------------------------------ tooltips
local function AddLine(tooltip, data)
	if not (tooltip and tooltip.GetItem and tooltip.AddLine) then return end
	local _, link = tooltip:GetItem()
	local id = (data and data.id) or (link and tonumber(link:match("item:(%d+)")))
	if not (link or id) then return end
	local t = Trend(link, id)
	if t and t.dir then
		tooltip:AddLine(Line(t), 1, 1, 1)
		tooltip:Show()
	end
end

local function HookTooltips()
	-- Off (user, 2026-12-12: nothing of this addon in item tooltips).
	if true then return end
	local function Safe(tooltip, data)
		local ok, err = pcall(AddLine, tooltip, data)
		if not ok then Report("Market tooltip", err) end
	end
	if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
		TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, Safe)
	else
		for _, tip in ipairs({ GameTooltip, ItemRefTooltip }) do
			if tip then tip:HookScript("OnTooltipSetItem", function(self) Safe(self) end) end
		end
	end
end

-- ------------------------------------------------------------ the whole market
local market = { rising = {}, falling = {}, ready = false, busy = false }
local Refresh -- the window, below
-- The window's order of the shown list, and its categories: built once when
-- the market, the tab or the sort changes, not on every scroll step (user,
-- 2026-12-13: with no cap the lists run to thousands).
local view = { list = {}, dirty = true }

local function ItemIDOf(key)
	return tonumber(key) or tonumber(key:match("^gr:(%d+):"))
end

-- Through every item Auctionator has, a few hundred a frame.
local function Compute(done)
	if market.busy then
		market.again = done or market.again or true
		return
	end
	local db = DB()
	if not db then return end
	market.busy = true
	local keys = {}
	for k, v in pairs(db) do
		if type(k) == "string" and type(v) == "table" and ItemIDOf(k) then keys[#keys + 1] = k end
	end
	local rising, falling = {}, {}
	local i = 1
	local ticker
	ticker = C_Timer.NewTicker(0, function()
		local ok, err = pcall(function()
			local d = DB() or {}
			local last = math.min(i + 399, #keys)
			for j = i, last do
				local k = keys[j]
				local okT, t = pcall(TrendOf, d[k])
				if okT and t and t.dir and t.now >= LIST_MIN_PRICE and t.base >= LIST_MIN_PRICE
					and (t.supplyNow or LIST_MIN_SUPPLY) >= LIST_MIN_SUPPLY then
					t.key, t.itemID = k, ItemIDOf(k)
					local into = t.dir == 1 and rising or falling
					into[#into + 1] = t
				end
			end
			i = last + 1
		end)
		if not ok then
			Report("Market scan", err)
			i = #keys + 1
		end
		if i <= #keys then return end
		ticker:Cancel()
		table.sort(rising, function(a, b) return a.price > b.price end)
		table.sort(falling, function(a, b) return a.price < b.price end)
		market.rising, market.falling, market.ready, market.busy = rising, falling, true, false
		view.dirty = true
		if done and done ~= true then done() end
		if Refresh then Refresh() end
		local again = market.again
		market.again = nil
		if again then Compute(again) end
	end)
end

local lastNotice = 0
local function OnDBUpdate()
	wipe(trendCache)
	fullDays = nil
	if BagAssistant_Refresh then BagAssistant_Refresh() end -- Bag Assistant's prices
	Compute(function()
		if GetTime() - lastNotice < NOTICE_EVERY then return end
		lastNotice = GetTime()
		DEFAULT_CHAT_FRAME:AddMessage(("|cffffd100Market|r after the Auctionator scan: |cff%s%d rising|r, |cff%s%d falling|r. Type |cffffffff/market|r to see them.")
			:format(Hex(UP), #market.rising, Hex(DOWN), #market.falling))
	end)
end

-- ------------------------------------------------------------ the window
-- Drawn like the game's auction house list (user, 2026-12-08: not plain
-- black): the auction house's own frame (PortraitFrameTemplate), the list
-- in an inset on the frame's own background (no marble, as its list),
-- column heads as its headers (click: sort),
-- rows striped and lit as its rows, prices as its coin columns, Rising and
-- Falling as tabs under the window.
local ROW_H, ROWS, HEAD_H = 20, 16, 19
local W = 680
local INSET_TOP, INSET_BOTTOM = -60, 26
local SCROLL_W = 26 -- the scroll bar, right of the rows
local LIST_W = W - 8 - SCROLL_W - 8
-- key, heading, width (the item takes the rest), justify
local COLS = {
	{ key = "name", head = "Item", justify = "LEFT" },
	{ key = "now", head = "Price now", width = 140, justify = "RIGHT" },
	{ key = "price", head = "Price", width = 70, justify = "RIGHT" },
	{ key = "supply", head = "Supply", width = 70, justify = "RIGHT" },
	{ key = "verdict", head = "Demand", width = 120, justify = "LEFT" },
}
do
	local rest = LIST_W
	for i = 2, #COLS do rest = rest - COLS[i].width end
	COLS[1].width = rest
	local x = 0
	for _, c in ipairs(COLS) do
		c.x = x
		x = x + c.width
	end
end
local CELL_PAD = 8
local NUM_FONT = _G.Number14FontWhite and "Number14FontWhite" or "GameFontHighlight"
local COIN_C, COIN_S = 34, 38 -- coin columns, copper on the right
local win, tab = nil, "rising"
local sortKey, sortUp -- nil: the biggest move first
-- Two views of a tab (user, 2026-12-13: "the whole list, and a categories
-- mode with item tiles in it"; then "tiles like these, not accordions"):
-- "list", the rows; "categories", the items by the auction house's own
-- categories (see Tree below) as boxes in a grid, in its order, each with its
-- count and its first items in the list's order; a click on a box opens its
-- subcategories as boxes, or, with none, shows all of it as the list (drill).
local mode = "list"
local drill -- in categories: the box shown whole as the list, or nil
local VIEW_H = ROWS * ROW_H -- the area the rows or boxes are drawn in
local BOX_COLS, BOX_SHOWN, BOX_GAP = 3, 2, 4 -- boxes a row, rows in view
local BOX_W = math.floor((LIST_W - (BOX_COLS - 1) * BOX_GAP) / BOX_COLS)
local BOX_H = math.floor((VIEW_H - (BOX_SHOWN - 1) * BOX_GAP) / BOX_SHOWN)
local BOX_HEAD_H, BOX_ITEM_H = 20, 26
local BOX_ITEMS = 4 -- items shown in a box; the rest: "+N more", a click

local ICON = {
	g = "|TInterface\\MoneyFrame\\UI-GoldIcon:13:13:4:0|t", -- as AuctionSell.lua
	s = "|TInterface\\MoneyFrame\\UI-SilverIcon:13:13:2:0|t",
	c = "|TInterface\\MoneyFrame\\UI-CopperIcon:13:13:2:0|t",
}
-- As the auction house's price column: from the biggest coin that is not 0
-- down, zeros included.
local function CoinParts(c)
	c = math.floor(c + 0.5)
	local g, s, k = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
	return g > 0 and (g .. ICON.g) or nil,
		(g > 0 or s > 0) and (s .. ICON.s) or nil,
		k .. ICON.c
end

local function Short(c)
	if BagAssistant_Short then return BagAssistant_Short(math.floor(c + 0.5)) end
	return tostring(math.floor(c + 0.5))
end

local function HasAtlas(name)
	return C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(name) and true or false
end

-- Name (quality coloured, with the suffix for gear), plain name, icon.
local function NameOf(t)
	local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
	local name, _, quality, _, _, _, _, _, _, icon = get(t.itemID)
	if not name then
		if C_Item and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(t.itemID) end
		local i = C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(t.itemID)
		return "item " .. t.itemID, "", i
	end
	local suffix = t.key:match("^gr:%d+:(%d+)")
	local labels = Auctionator and Auctionator.Utilities and Auctionator.Utilities.SuffixLabels
	if suffix and type(labels) == "table" and labels[tonumber(suffix)] then
		name = name .. " " .. tostring(labels[tonumber(suffix)]) -- "of Spirit"
	end
	local plain = name
	local color = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
	if color and color.hex then name = color.hex .. name .. "|r" end
	return name, plain, icon
end

local function Cell(row, col, font)
	local s = row:CreateFontString(nil, "OVERLAY", font or NUM_FONT)
	s:SetPoint("LEFT", row, "LEFT", col.x + CELL_PAD, 0)
	s:SetWidth(col.width - 2 * CELL_PAD)
	s:SetJustifyH(col.justify)
	s:SetWordWrap(false)
	return s
end

local function NewRow(i)
	local r = CreateFrame("Button", nil, win.list)
	r:SetSize(LIST_W, ROW_H)
	r:SetPoint("TOPLEFT", win.list, "TOPLEFT", 0, -(i - 1) * ROW_H)
	r.stripe = r:CreateTexture(nil, "BACKGROUND")
	r.stripe:SetAllPoints()
	local hl = r:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints()
	if HasAtlas("auctionhouse-ui-row-highlight") then
		hl:SetAtlas("auctionhouse-ui-row-highlight")
		hl:SetBlendMode("ADD")
	else
		hl:SetColorTexture(1, 1, 1, 0.08)
	end
	local nameCol, nowCol = COLS[1], COLS[2]
	r.icon = r:CreateTexture(nil, "ARTWORK")
	r.icon:SetSize(16, 16)
	r.icon:SetPoint("LEFT", nameCol.x + CELL_PAD, 0)
	r.name = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	r.name:SetPoint("LEFT", r.icon, "RIGHT", 6, 0)
	r.name:SetWidth(nameCol.width - 2 * CELL_PAD - 22)
	r.name:SetJustifyH("LEFT")
	r.name:SetWordWrap(false)
	-- The price as the auction house shows it: each coin in a column.
	local right = nowCol.x + nowCol.width - CELL_PAD
	local function Coin(w, x)
		local s = r:CreateFontString(nil, "OVERLAY", NUM_FONT)
		s:SetWidth(w)
		s:SetJustifyH("RIGHT")
		s:SetPoint("RIGHT", r, "LEFT", x, 0)
		return s
	end
	r.c = Coin(COIN_C, right)
	r.s = Coin(COIN_S, right - COIN_C)
	r.g = Coin(nowCol.width - 2 * CELL_PAD - COIN_C - COIN_S, right - COIN_C - COIN_S)
	r.change = Cell(r, COLS[3])
	r.supply = Cell(r, COLS[4])
	r.verdict = Cell(r, COLS[5], "GameFontHighlight")
	r:SetScript("OnEnter", function(self)
		if not self.itemID then return end
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetHyperlink("item:" .. self.itemID)
		GameTooltip:Show()
	end)
	r:SetScript("OnLeave", function() GameTooltip:Hide() end)
	return r
end

local function Colored(v, good)
	local c = (v >= 0) == good and UP or DOWN
	return ("|cff%s%s|r"):format(Hex(c), Pct(v))
end

-- The list of the tab, in the order of the column clicked.
local function Sorted()
	local list = market[tab] or {}
	if not sortKey then return list end
	local copy, plain = {}, {}
	for i, t in ipairs(list) do
		copy[i] = t
		if sortKey == "name" then plain[t] = select(2, NameOf(t)) end
	end
	local function Value(t)
		if sortKey == "name" then return plain[t] end
		if sortKey == "now" then return t.now end
		if sortKey == "price" then return t.price end
		if sortKey == "supply" then return t.supply or 0 end
		return t.verdict or ""
	end
	table.sort(copy, function(a, b)
		local va, vb = Value(a), Value(b)
		if va == vb then return math.abs(a.price) > math.abs(b.price) end
		if sortUp then return va < vb end
		return va > vb
	end)
	return copy
end

-- The shown list, in its order: built again only when view.dirty.
local function View()
	if view.dirty then
		view.dirty = false
		view.list = Sorted()
		view.groups = nil
	end
	return view
end

-- ------------------------------------------------------------ categories
-- The auction house's own categories, in its order (user, 2026-12-13: "take
-- the categories from the auction house"): Weapons, Armor, Containers,
-- Consumables, Trade Goods, Ammo, Recipes, Quest Items, Miscellaneous; and
-- as there, a category opens into its subcategories, a subcategory into its
-- items (user, 2026-12-13: "category, click, subcategory, and then the
-- gear"). A category deeper in the game's tree opens the same way, down to
-- one with no subcategories: that one shows its items. The tree is the
-- game's AuctionCategories (Blizzard_AuctionHouseUI, the one Auctionator
-- reads) once the auction house has been opened; before that a copy of it
-- below. An item goes to the first category whose filters take its class,
-- subclass and inventory type, then down into the first subcategory that
-- takes it; one no category takes, to Miscellaneous; one taken by a category
-- but none of its subcategories stays in an "Other" box of that category;
-- one the client knows nothing of yet, to Other at the end (not cached: it
-- moves when its data comes).
local WEAPON, MISC = 2, 15 -- item classes (Enum.ItemClass)
local function F(classID, subClassID) return { classID = classID, subClassID = subClassID } end
local function G(name, fallback) return type(_G[name]) == "string" and _G[name] or fallback end

-- A subclass's name from the game (localized), else the English one.
local function SubName(classID, subClassID, english)
	local get = (C_Item and C_Item.GetItemSubClassInfo) or GetItemSubClassInfo
	if get then
		local ok, name = pcall(get, classID, subClassID)
		if ok and type(name) == "string" and name ~= "" then return name end
	end
	return english
end

-- Subcategories of class classID: { english name, subclass, subclass... };
-- name = "...": a name of its own instead of the subclass's.
local function Subs(classID, list)
	local out = {}
	for i, e in ipairs(list) do
		local filters = {}
		for j = 1, #e do filters[j] = F(classID, e[j]) end
		out[i] = { name = e.name or SubName(classID, e[1], e.en), filters = filters }
	end
	return out
end

-- The copy, from the classic auction house's list (built when first needed,
-- so the game's names are there).
local fallbackTree
local function FallbackTree()
	if fallbackTree then return fallbackTree end
	local function Top(global, english, classID, subs)
		return { name = G(global, english), filters = { F(classID) }, subCategories = subs }
	end
	fallbackTree = {
		{ name = G("AUCTION_CATEGORY_WEAPONS", "Weapons"), subCategories = Subs(WEAPON, {
			{ name = G("AUCTION_SUBCATEGORY_ONE_HANDED", "One-Handed"), 0, 4, 7, 15, 13 },
			{ name = G("AUCTION_SUBCATEGORY_TWO_HANDED", "Two-Handed"), 1, 5, 8, 6, 10 },
			{ name = G("AUCTION_SUBCATEGORY_RANGED", "Ranged"), 2, 18, 3, 16, 19 },
			{ name = G("AUCTION_SUBCATEGORY_MISCELLANEOUS", "Miscellaneous"), 20, 14 },
		}) },
		Top("AUCTION_CATEGORY_ARMOR", "Armor", 4, Subs(4, {
			{ en = "Cloth", 1 }, { en = "Leather", 2 }, { en = "Mail", 3 }, { en = "Plate", 4 },
			{ en = "Shields", 6 }, { en = "Librams", 7 }, { en = "Idols", 8 }, { en = "Totems", 9 },
			{ en = "Miscellaneous", 0 },
		})),
		Top("AUCTION_CATEGORY_CONTAINERS", "Containers", 1, Subs(1, {
			{ en = "Bag", 0 }, { en = "Soul Bag", 1 }, { en = "Herb Bag", 2 }, { en = "Enchanting Bag", 3 },
			{ en = "Engineering Bag", 4 },
		})),
		Top("AUCTION_CATEGORY_CONSUMABLES", "Consumables", 0, Subs(0, {
			{ en = "Food & Drink", 5 }, { en = "Potion", 1 }, { en = "Elixir", 2 }, { en = "Flask", 3 },
			{ en = "Bandage", 7 }, { en = "Item Enhancement", 6 }, { en = "Scroll", 4 },
			{ name = G("AUCTION_SUBCATEGORY_MISCELLANEOUS", "Miscellaneous"), 8, 0 },
		})),
		Top("AUCTION_CATEGORY_TRADE_GOODS", "Trade Goods", 7, Subs(7, {
			{ en = "Cloth", 5 }, { en = "Leather", 6 }, { en = "Metal & Stone", 7 }, { en = "Meat", 8 },
			{ en = "Herb", 9 }, { en = "Elemental", 10 }, { en = "Enchanting", 12 }, { en = "Parts", 1 },
			{ en = "Explosives", 2 }, { en = "Devices", 3 },
			{ name = G("AUCTION_SUBCATEGORY_MISCELLANEOUS", "Miscellaneous"), 11, 0 },
		})),
		Top("AUCTION_CATEGORY_AMMO", "Ammo", 6, Subs(6, { { en = "Arrow", 2 }, { en = "Bullet", 3 } })),
		Top("AUCTION_CATEGORY_RECIPES", "Recipes", 9, Subs(9, {
			{ en = "Book", 0 }, { en = "Leatherworking", 1 }, { en = "Tailoring", 2 }, { en = "Engineering", 3 },
			{ en = "Blacksmithing", 4 }, { en = "Cooking", 5 }, { en = "Alchemy", 6 }, { en = "First Aid", 7 },
			{ en = "Enchanting", 8 }, { en = "Fishing", 9 },
		})),
		Top("AUCTION_CATEGORY_QUEST_ITEMS", "Quest Items", 12),
		Top("AUCTION_CATEGORY_MISCELLANEOUS", "Miscellaneous", MISC, Subs(MISC, {
			{ en = "Junk", 0 }, { en = "Reagent", 1 }, { en = "Companion Pets", 2 }, { en = "Holiday", 3 },
			{ en = "Mount", 5 }, { en = "Other", 4 },
		})),
	}
	return fallbackTree
end

local function FilterHit(f, cls, sub, inv)
	if type(f) ~= "table" or f.classID == nil or f.classID ~= cls then return false end
	if f.subClassID ~= nil and f.subClassID ~= sub then return false end
	-- The inventory type only when both are known.
	if f.inventoryType ~= nil and inv ~= nil and f.inventoryType ~= inv then return false end
	return true
end

-- A category takes an item by its own filters or one of its subcategories'.
local function NodeHit(node, cls, sub, inv)
	if type(node) ~= "table" then return false end
	if type(node.filters) == "table" then
		for _, f in ipairs(node.filters) do
			if FilterHit(f, cls, sub, inv) then return true end
		end
	end
	if type(node.subCategories) == "table" then
		for _, s in ipairs(node.subCategories) do
			if NodeHit(s, cls, sub, inv) then return true end
		end
	end
	return false
end

-- Whether a category holds the item class classID anywhere in it.
local function NodeHas(node, classID)
	if type(node) ~= "table" then return false end
	if type(node.filters) == "table" then
		for _, f in ipairs(node.filters) do
			if type(f) == "table" and f.classID == classID then return true end
		end
	end
	if type(node.subCategories) == "table" then
		for _, s in ipairs(node.subCategories) do
			if NodeHas(s, classID) then return true end
		end
	end
	return false
end

-- A category as the window keeps it: its name, its key (the names down to
-- it: "Armor/Cloth"), its place among its kin, its subcategories.
local function Rec(node, parentKey, order)
	local name = tostring(node.name or "?")
	local key = parentKey and (parentKey .. "/" .. name) or name
	local r = { node = node, label = name, key = key, order = order, children = {} }
	if type(node.subCategories) == "table" then
		for j, s in ipairs(node.subCategories) do
			if type(s) == "table" then r.children[#r.children + 1] = Rec(s, key, j) end
		end
	end
	return r
end

-- The tree in use: the game's when it has one, else the copy. Changing it
-- forgets every item's place.
local OTHER = { key = "\001other", label = "Other", order = math.huge, children = {} }
local pathCache = {}
local tree, treeFrom
local function Tree()
	local live = type(AuctionCategories) == "table" and AuctionCategories[1] and AuctionCategories or nil
	local from = live or FallbackTree()
	if from == treeFrom then return tree end
	treeFrom = from
	wipe(pathCache)
	tree = { tops = {} }
	for i, node in ipairs(from) do
		if type(node) == "table" then
			local r = Rec(node, nil, i)
			tree.tops[#tree.tops + 1] = r
			if not tree.misc and NodeHas(node, MISC) then tree.misc = r end
		end
	end
	tree.misc = tree.misc or { key = "\001misc", label = G("AUCTION_CATEGORY_MISCELLANEOUS", "Miscellaneous"), order = #from + 1, children = {} }
	return tree
end

-- An item's class, subclass and inventory type from the game's own item
-- data (GetItemInfoInstant: the client's files, no server query).
local function ItemClass(itemID)
	local cls, sub
	local instant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
	if instant then
		local ok, _, _, _, _, _, a, b = pcall(instant, itemID)
		if ok then cls, sub = a, b end
	end
	if type(cls) ~= "number" then
		local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
		local ok, _, _, _, _, _, _, _, _, _, _, _, a, b = pcall(get, itemID)
		if ok then cls, sub = a, b end
	end
	if type(cls) ~= "number" then return nil end
	local inv
	if C_Item and C_Item.GetItemInventoryTypeByID then
		local ok, v = pcall(C_Item.GetItemInventoryTypeByID, itemID)
		if ok and type(v) == "number" then inv = v end
	end
	return cls, sub, inv
end

-- An item's categories, top first, down to the deepest that takes it; nil
-- while its data has not come.
local function PathOf(itemID)
	local t = Tree()
	local p = pathCache[itemID]
	if p then return p end
	local cls, sub, inv = ItemClass(itemID)
	if not cls then return nil end
	local r = t.misc
	for _, top in ipairs(t.tops) do
		if NodeHit(top.node, cls, sub, inv) then
			r = top
			break
		end
	end
	p = { r }
	while r.children[1] do
		local nextR
		for _, c in ipairs(r.children) do
			if NodeHit(c.node, cls, sub, inv) then
				nextR = c
				break
			end
		end
		if not nextR then break end
		p[#p + 1] = nextR
		r = nextR
	end
	pathCache[itemID] = p
	return p
end

-- The way down the categories: { key, label } each, top first; the grid
-- shows what is in the last one (none: the top categories).
local nav, navOffsets = {}, {} -- and the scroll of each grid left, back to it

-- The boxes of the grid in view, in the auction house's order: { key, label,
-- order, items (the list's order), kids (opens into subcategories) }. Kept
-- per place until the list changes.
local function Groups()
	local v = View()
	local was = treeFrom
	Tree() -- the auction house opened since: its own tree, all sorted again
	if treeFrom ~= was or not v.groups then v.groups = {} end
	local d = #nav
	local where = {}
	for i = 1, d do where[i] = nav[i].key end
	where = table.concat(where, "\002")
	if v.groups[where] then return v.groups[where] end
	local groups, byKey = {}, {}
	local rest = d > 0 and { key = "\001rest", label = "Other", order = math.huge, children = {} } or nil
	v.classPending = false
	for _, t in ipairs(v.list) do
		local p = PathOf(t.itemID)
		local r
		if not p then
			v.classPending = true
			if d == 0 then r = OTHER end
		else
			local inside = true
			for i = 1, d do
				if not (p[i] and p[i].key == nav[i].key) then
					inside = false
					break
				end
			end
			if inside then r = p[d + 1] or rest end
		end
		if r then
			local g = byKey[r.key]
			if not g then
				g = { key = r.key, label = r.label, order = r.order, items = {}, kids = r.children[1] ~= nil }
				byKey[r.key] = g
				groups[#groups + 1] = g
			end
			g.items[#g.items + 1] = t
		end
	end
	table.sort(groups, function(a, b)
		if a.order ~= b.order then return a.order < b.order end
		return a.label < b.label
	end)
	v.groups[where] = groups
	return groups
end

local function Highlight(f)
	local hl = f:CreateTexture(nil, "HIGHLIGHT")
	hl:SetAllPoints()
	if HasAtlas("auctionhouse-ui-row-highlight") then
		hl:SetAtlas("auctionhouse-ui-row-highlight")
		hl:SetBlendMode("ADD")
	else
		hl:SetColorTexture(1, 1, 1, 0.08)
	end
end

local BOX_ICON = {
	g = "|TInterface\\MoneyFrame\\UI-GoldIcon:10:10:1:0|t",
	s = "|TInterface\\MoneyFrame\\UI-SilverIcon:10:10:1:0|t",
	c = "|TInterface\\MoneyFrame\\UI-CopperIcon:10:10:1:0|t",
}
-- The price on one line: "1g 45s 2c" with the coins.
local function CoinText(c)
	c = math.floor(c + 0.5)
	local g, s, k = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
	local out = {}
	if g > 0 then out[#out + 1] = g .. BOX_ICON.g end
	if g > 0 or s > 0 then out[#out + 1] = s .. BOX_ICON.s end
	out[#out + 1] = k .. BOX_ICON.c
	return table.concat(out, " ")
end

local function Pooled(pool, i, make)
	local f = pool[i]
	if not f then
		f = make()
		pool[i] = f
	end
	return f
end

local function HideAll(pool)
	for i = 1, #pool do
		pool[i].itemID, pool[i].cat = nil, nil
		pool[i]:Hide()
	end
end

local Enter -- below: open a box

-- A category box (user, 2026-12-13: "tiles like these, not accordions"): a
-- frame with the category and its count on top, its first BOX_ITEMS items
-- under it, two lines each: name and price move; price now, demand, supply
-- move. "+N more" under them; a click anywhere opens it (Enter).
local function NewBox()
	local b = CreateFrame("Button", nil, win.list)
	b:SetSize(BOX_W, BOX_H)
	local bg = b:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	bg:SetColorTexture(0, 0, 0, 0.35)
	-- A thin edge, gold as the headings of the game's own panels.
	local function Edge(p1, p2, w, h)
		local e = b:CreateTexture(nil, "BORDER")
		e:SetPoint(p1)
		e:SetPoint(p2)
		if w then e:SetWidth(w) else e:SetHeight(h) end
		e:SetColorTexture(1, 0.82, 0, 0.3)
	end
	Edge("TOPLEFT", "TOPRIGHT", nil, 1)
	Edge("BOTTOMLEFT", "BOTTOMRIGHT", nil, 1)
	Edge("TOPLEFT", "BOTTOMLEFT", 1, nil)
	Edge("TOPRIGHT", "BOTTOMRIGHT", 1, nil)
	local head = b:CreateTexture(nil, "BORDER")
	head:SetPoint("TOPLEFT", 1, -1)
	head:SetPoint("TOPRIGHT", -1, -1)
	head:SetHeight(BOX_HEAD_H - 1)
	head:SetColorTexture(1, 0.82, 0, 0.1)
	Highlight(b)
	b.count = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	b.count:SetPoint("TOPRIGHT", -6, -5)
	b.count:SetJustifyH("RIGHT")
	b.title = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	b.title:SetPoint("TOPLEFT", 6, -4)
	b.title:SetPoint("RIGHT", b.count, "LEFT", -4, 0)
	b.title:SetJustifyH("LEFT")
	b.title:SetWordWrap(false)
	b.more = b:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	b.more:SetPoint("BOTTOM", 0, 5)
	local function Open(self)
		local box = self.box or self
		if box.cat then Enter(box.cat) end
	end
	b:SetScript("OnClick", Open)
	b.lines = {}
	local w = BOX_W - 8
	for i = 1, BOX_ITEMS do
		-- Its own button for the item's tooltip; a click opens the box too.
		local l = CreateFrame("Button", nil, b)
		l:SetSize(w, BOX_ITEM_H)
		l:SetPoint("TOPLEFT", 4, -(BOX_HEAD_H + 2 + (i - 1) * (BOX_ITEM_H + 1)))
		l.box = b
		Highlight(l)
		l.icon = l:CreateTexture(nil, "ARTWORK")
		l.icon:SetSize(22, 22)
		l.icon:SetPoint("LEFT", 2, 0)
		local function Text(point, x, y, width, justify)
			local s = l:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			s:SetPoint(point, l, point, x, y)
			s:SetWidth(width)
			s:SetJustifyH(justify)
			s:SetWordWrap(false)
			return s
		end
		local left = 28
		l.name = Text("TOPLEFT", left, -1, w - left - 50, "LEFT")
		l.change = Text("TOPRIGHT", -2, -1, 48, "RIGHT")
		l.money = Text("BOTTOMLEFT", left, 1, 84, "LEFT")
		l.verdict = Text("BOTTOMLEFT", left + 86, 1, 46, "LEFT")
		l.supply = Text("BOTTOMRIGHT", -2, 1, w - left - 86 - 46 - 2, "RIGHT")
		l:SetScript("OnEnter", function(self)
			if not self.itemID then return end
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetHyperlink("item:" .. self.itemID)
			GameTooltip:Show()
		end)
		l:SetScript("OnLeave", function() GameTooltip:Hide() end)
		l:SetScript("OnClick", Open)
		b.lines[i] = l
	end
	return b
end

local function PlaceBox(b, c, x, y)
	b.cat = c
	b:ClearAllPoints()
	b:SetPoint("TOPLEFT", win.list, "TOPLEFT", x, -y)
	b.title:SetText(c.label)
	b.count:SetText(#c.items)
	for i, l in ipairs(b.lines) do
		local t = c.items[i]
		if t then
			local name, _, icon = NameOf(t)
			l.itemID = t.itemID
			l.icon:SetTexture(icon or "Interface\\Icons\\INV_Misc_QuestionMark")
			l.name:SetText(name)
			l.change:SetText(Colored(t.price, true))
			l.money:SetText(CoinText(t.now))
			-- "Demand" in the tab's colour: rising in Rising, falling in Falling.
			l.verdict:SetText(t.verdict and ("|cff%sDemand|r"):format(Hex(t.dir == 1 and UP or DOWN)) or "")
			l.supply:SetText(t.supply and Colored(t.supply, false) or "|cff808080-|r")
			l:Show()
		else
			l.itemID = nil
			l:Hide()
		end
	end
	local more = #c.items - BOX_ITEMS
	if c.kids then
		b.more:SetText(more > 0 and ("+%d more: click for its categories"):format(more) or "Click for its categories")
	else
		b.more:SetText(more > 0 and ("+%d more: click for all"):format(more) or "")
	end
	b:Show()
end

-- The grid: BOX_COLS boxes a row, BOX_SHOWN rows in view; the scroll counts
-- rows of boxes, ROW_H each on the bar. Only the boxes in view have frames.
local function DrawGrid(cats)
	local rows = math.ceil(#cats / BOX_COLS)
	FauxScrollFrame_Update(win.scroll, rows, BOX_SHOWN, ROW_H)
	local offset = math.min(FauxScrollFrame_GetOffset(win.scroll), math.max(0, rows - BOX_SHOWN))
	local n = 0
	for r = 0, BOX_SHOWN - 1 do
		for k = 1, BOX_COLS do
			local c = cats[(offset + r) * BOX_COLS + k]
			if c then
				n = n + 1
				PlaceBox(Pooled(win.boxes, n, NewBox), c, (k - 1) * (BOX_W + BOX_GAP), r * (BOX_H + BOX_GAP))
			end
		end
	end
	for i = n + 1, #win.boxes do
		win.boxes[i].cat = nil
		win.boxes[i]:Hide()
	end
end

local function DrawList(list)
	FauxScrollFrame_Update(win.scroll, #list, ROWS, ROW_H)
	local offset = FauxScrollFrame_GetOffset(win.scroll)
	local stripes = HasAtlas("auctionhouse-rowstripe-1")
	for i = 1, ROWS do
		local r = win.rows[i]
		local n = offset + i
		local t = list[n]
		if t then
			local name, _, icon = NameOf(t)
			r.itemID = t.itemID
			-- Every other line striped, by its place in the list, as the
			-- auction house does.
			if stripes then
				r.stripe:SetAtlas(n % 2 == 1 and "auctionhouse-rowstripe-1" or "auctionhouse-rowstripe-2")
			else
				r.stripe:SetColorTexture(1, 1, 1, n % 2 == 1 and 0.04 or 0)
			end
			r.icon:SetTexture(icon or "Interface\\Icons\\INV_Misc_QuestionMark")
			r.name:SetText(name)
			local g, s, c = CoinParts(t.now)
			r.g:SetText(g or "")
			r.s:SetText(s or "")
			r.c:SetText(c)
			r.change:SetText(Colored(t.price, true))
			-- Less on sale is good for a seller: green.
			r.supply:SetText(t.supply and Colored(t.supply, false) or "|cff808080-|r")
			r.verdict:SetText(t.verdict and ("|cff%s%s|r"):format(Hex(t.dir == 1 and UP or DOWN), t.verdict) or "")
			r:Show()
		else
			r.itemID = nil
			r:Hide()
		end
	end
end

local SUB_LIST = ("From Auctionator's full scans: the last %d scan days against up to %d before; price moves of %d%% or more. Click a column to sort."):format(
	RECENT_DAYS, BASE_DAYS, PRICE_MOVE * 100)
local SUB_GRID = ("Price moves of %d%% or more, by the auction house's categories. A box: its first %d in the order of the column clicked; under each name the price now, the demand, the supply move. Click a box to open it."):format(
	PRICE_MOVE * 100, BOX_ITEMS)

local function TabText(t, text)
	t:SetText(text)
	if PanelTemplates_TabResize then pcall(PanelTemplates_TabResize, t, 0) end
end

function Refresh()
	if not (win and win:IsShown()) then return end
	TabText(win.tabs[1], ("Rising (%d)"):format(#market.rising))
	TabText(win.tabs[2], ("Falling (%d)"):format(#market.falling))
	for _, h in ipairs(win.heads) do
		if h.arrow then
			h.arrow:SetShown(h.key == sortKey)
			h.arrow:SetRotation(sortUp and 0 or math.pi)
		end
	end
	-- The real counts (user, 2026-12-13: no "100 biggest" any more).
	local foot = ("Only items worth %s or more with %d or more on sale; no cap: %d rising, %d falling."):format(
		Short(LIST_MIN_PRICE), LIST_MIN_SUPPLY, #market.rising, #market.falling)
	local v = View()
	local cat, groups
	if mode == "categories" then
		groups = Groups()
		if not groups[1] and nav[1] then
			-- Nothing of that category in this tab, or after a scan: the top.
			wipe(nav)
			wipe(navOffsets)
			drill = nil
			groups = Groups()
		end
		if drill then
			for _, g in ipairs(groups) do
				if g.key == drill.key then cat = g end
			end
			if not cat then drill = nil end
		end
	end
	-- Where in the categories: "Armor > Cloth".
	local where = {}
	for i, n in ipairs(nav) do where[i] = n.label end
	if cat then where[#where + 1] = cat.label end
	where = table.concat(where, " > ")
	if cat then
		HideAll(win.boxes)
		DrawList(cat.items)
		foot = ("%s: all %d %s items."):format(where, #cat.items, tab)
	elseif mode == "categories" then
		HideAll(win.rows)
		DrawGrid(groups)
		if nav[1] then
			local n = 0
			for _, g in ipairs(groups) do n = n + #g.items end
			foot = ("%s: %d %s items in %d categories."):format(where, n, tab, #groups)
		end
	else
		HideAll(win.boxes)
		DrawList(v.list)
	end
	win.foot:SetText(foot)
	local up = mode == "categories" and (cat or nav[1])
	win.back:SetShown(up and true or false)
	if up then
		-- Back one step: to the category above, or the top.
		local to = cat and nav[#nav] or (not cat and nav[#nav - 1])
		win.back:SetText(to and ("Back to %s"):format(to.label) or "Back to categories")
	end
	win.sub:SetText(mode == "categories" and not cat and SUB_GRID or SUB_LIST)
	local list0 = market[tab] or {}
	if not DB() then
		win.empty:SetText("Auctionator is not on: the market comes from its scans.")
	elseif market.busy and not market.ready then
		win.empty:SetText("Reading Auctionator's prices...")
	elseif #list0 == 0 and #(market[tab == "rising" and "falling" or "rising"] or {}) > 0 then
		-- The scans are there, just nothing this way (user, 2026-12-08: it
		-- said "nothing yet" beside a Rising list).
		win.empty:SetText(("Nothing %s by %d%% or more now."):format(tab, PRICE_MOVE * 100))
	elseif #list0 == 0 then
		-- MIN_DAYS: the last RECENT_DAYS and at least MIN_BASE before them.
		win.empty:SetText(("Nothing yet. Run a full scan in Auctionator's tab, best once a day: an item shows once it is in %d full scans on different days, the last %d against the ones before."):format(MIN_DAYS, RECENT_DAYS))
	else
		win.empty:SetText("")
	end
end

local function SelectTab(i)
	tab = i == 1 and "rising" or "falling"
	view.dirty = true
	if PanelTemplates_SetTab then pcall(PanelTemplates_SetTab, win, i) end
	FauxScrollFrame_SetOffset(win.scroll, 0)
	win.scroll:SetVerticalScroll(0)
	Refresh()
end

-- A header as the auction house's: the game's column button, its sort arrow.
local function Header(col)
	local ok, h = pcall(CreateFrame, "Button", nil, win.headers, "ColumnDisplayButtonShortTemplate")
	if not (ok and h) then
		h = CreateFrame("Button", nil, win.headers)
		local fs = h:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		fs:SetPoint("LEFT", 8, 0)
		h:SetFontString(fs)
	end
	h:SetSize(col.width, HEAD_H)
	h:SetPoint("TOPLEFT", win.headers, "TOPLEFT", col.x, 0)
	h:SetText(col.head)
	h.key = col.key
	if HasAtlas("auctionhouse-ui-sortarrow") then
		h.arrow = h:CreateTexture(nil, "OVERLAY")
		h.arrow:SetAtlas("auctionhouse-ui-sortarrow", true)
		h.arrow:SetPoint("LEFT", h:GetFontString(), "RIGHT", 3, 0)
		h.arrow:Hide()
	end
	h:SetScript("OnClick", function(self)
		if sortKey == self.key then
			sortUp = not sortUp
		else
			sortKey = self.key
			sortUp = self.key == "name" or self.key == "verdict"
		end
		view.dirty = true
		Refresh()
	end)
	return h
end

-- List or Categories (user, 2026-12-13), kept for the character.
local function SelectMode(i)
	mode = i == 2 and "categories" or "list"
	drill = nil
	wipe(nav)
	wipe(navOffsets)
	if type(AuctionHouseAssistantDB) == "table" then AuctionHouseAssistantDB.marketMode = mode end
	if PanelTemplates_SetTab then pcall(PanelTemplates_SetTab, win.modes, i) end
	FauxScrollFrame_SetOffset(win.scroll, 0)
	win.scroll:SetVerticalScroll(0)
	Refresh()
end

-- A box opened: into its subcategories, or, with none, all of it as the
-- list. The grid's scroll kept to come back to.
function Enter(g)
	navOffsets[#nav + 1] = FauxScrollFrame_GetOffset(win.scroll)
	if g.kids then
		nav[#nav + 1] = { key = g.key, label = g.label }
	else
		drill = { key = g.key, label = g.label }
	end
	FauxScrollFrame_SetOffset(win.scroll, 0)
	win.scroll:SetVerticalScroll(0)
	Refresh()
end

-- One step back: from the list to its grid, or from a grid to the one above,
-- where it was.
local function Back()
	if drill then
		drill = nil
	else
		nav[#nav] = nil
	end
	local offset = navOffsets[#nav + 1] or 0
	navOffsets[#nav + 1] = nil
	FauxScrollFrame_SetOffset(win.scroll, offset)
	Refresh()
	-- The bar to where the grid is.
	local bar = win.scroll.ScrollBar or _G[win.scroll:GetName() .. "ScrollBar"]
	if bar then bar:SetValue(FauxScrollFrame_GetOffset(win.scroll) * ROW_H) end
end

local function Window()
	if win then return win end
	local ok
	ok, win = pcall(CreateFrame, "Frame", "JDAAMarketFrame", UIParent, "PortraitFrameTemplate")
	if not (ok and win) then
		win = CreateFrame("Frame", "JDAAMarketFrame", UIParent)
		local bg = win:CreateTexture(nil, "BACKGROUND")
		bg:SetAllPoints()
		bg:SetColorTexture(0, 0, 0, 1)
		local close = CreateFrame("Button", nil, win, "UIPanelCloseButton")
		close:SetPoint("TOPRIGHT", 2, 2)
	end
	win:SetSize(W, -INSET_TOP + 4 + HEAD_H + 6 + ROWS * ROW_H + 8 + INSET_BOTTOM)
	win:SetPoint("CENTER")
	win:SetFrameStrata("HIGH")
	win:SetToplevel(true)
	win:SetClampedToScreen(true)
	win:EnableMouse(true)
	win:SetMovable(true)
	win:RegisterForDrag("LeftButton")
	win:SetScript("OnDragStart", win.StartMoving)
	win:SetScript("OnDragStop", win.StopMovingOrSizing)
	tinsert(UISpecialFrames, "JDAAMarketFrame") -- Esc closes it
	if win.SetTitle then
		pcall(win.SetTitle, win, "Market Moves")
	elseif win.TitleText then
		win.TitleText:SetText("Market Moves")
	end
	if win.SetPortraitToAsset then
		pcall(win.SetPortraitToAsset, win, "Interface\\Icons\\INV_Misc_Coin_01")
	elseif win.portrait and SetPortraitToTexture then
		pcall(SetPortraitToTexture, win.portrait, "Interface\\Icons\\INV_Misc_Coin_01")
	end
	win.sub = win:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	win.sub:SetPoint("TOPLEFT", 66, -32)
	win.sub:SetWidth(W - 78)
	win.sub:SetJustifyH("LEFT")
	win.sub:SetTextColor(0.75, 0.75, 0.75)
	win.sub:SetText(SUB_LIST)
	-- The list: an inset on the frame's own background, as the auction
	-- house's list (user, 2026-12-08: marble was the wrong colour).
	local inset
	ok, inset = pcall(CreateFrame, "Frame", nil, win, "InsetFrameTemplate")
	if not (ok and inset) then inset = CreateFrame("Frame", nil, win) end
	inset:SetPoint("TOPLEFT", 4, INSET_TOP)
	inset:SetPoint("BOTTOMRIGHT", -6, INSET_BOTTOM)
	-- Its marble swapped for the rock, darkened to the colour under the
	-- auction house's lists (measured: 25 23 21; the plain rock 53 48 43).
	local listBg = inset.Bg or inset:CreateTexture(nil, "BACKGROUND")
	listBg:SetAllPoints()
	listBg:SetTexture("Interface\\FrameGeneral\\UI-Background-Rock", "REPEAT", "REPEAT")
	listBg:SetHorizTile(true)
	listBg:SetVertTile(true)
	listBg:SetVertexColor(0.47, 0.48, 0.49)
	listBg:Show()
	win.headers = CreateFrame("Frame", nil, inset)
	win.headers:SetSize(LIST_W, HEAD_H)
	win.headers:SetPoint("TOPLEFT", 4, -1)
	win.heads = {}
	for _, col in ipairs(COLS) do win.heads[#win.heads + 1] = Header(col) end
	win.list = CreateFrame("Frame", nil, inset)
	win.list:SetSize(LIST_W, ROWS * ROW_H)
	win.list:SetPoint("TOPLEFT", win.headers, "BOTTOMLEFT", 0, -6)
	win.scroll = CreateFrame("ScrollFrame", "JDAAMarketScroll", inset, "FauxScrollFrameTemplate")
	win.scroll:SetPoint("TOPLEFT", win.list, "TOPLEFT")
	win.scroll:SetPoint("BOTTOMRIGHT", win.list, "BOTTOMRIGHT")
	win.scroll:SetScript("OnVerticalScroll", function(self, offset)
		FauxScrollFrame_OnVerticalScroll(self, offset, ROW_H, Refresh)
	end)
	-- In the grid a row of boxes is ROW_H on the bar: the wheel moves one
	-- row; the list (and a category's list) keeps the game's step.
	local wheel = win.scroll:GetScript("OnMouseWheel")
	win.scroll:SetScript("OnMouseWheel", function(self, delta)
		if mode ~= "categories" or drill then
			if wheel then wheel(self, delta) end
			return
		end
		local bar = self.ScrollBar or _G[self:GetName() .. "ScrollBar"]
		if bar then bar:SetValue(bar:GetValue() - delta * ROW_H) end
	end)
	win.rows = {}
	for i = 1, ROWS do win.rows[i] = NewRow(i) end
	win.boxes = {} -- made as they come into view
	win.empty = inset:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	win.empty:SetPoint("TOP", win.list, "TOP", 0, -45)
	win.empty:SetWidth(LIST_W - 90)
	-- Its text, with the counts, set in Refresh.
	win.foot = win:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	win.foot:SetPoint("BOTTOMLEFT", 12, 9)
	-- One step back in the categories (the Categories tab: to the top).
	win.back = CreateFrame("Button", nil, win, "UIPanelButtonTemplate")
	win.back:SetSize(190, 20)
	win.back:SetPoint("BOTTOMRIGHT", -10, 4)
	win.back:SetText("Back to categories")
	win.back:SetScript("OnClick", Back)
	win.back:Hide()
	-- Rising and Falling: tabs under the window, as the auction house's.
	win.tabs = {}
	for i, text in ipairs({ "Rising", "Falling" }) do
		local okT, t = pcall(CreateFrame, "Button", "JDAAMarketFrameTab" .. i, win, "PanelTabButtonTemplate")
		if not (okT and t) then
			t = CreateFrame("Button", "JDAAMarketFrameTab" .. i, win, "UIPanelButtonTemplate")
			t:SetSize(110, 22)
		end
		t:SetID(i)
		if i == 1 then
			t:SetPoint("TOPLEFT", win, "BOTTOMLEFT", 20, 2)
		else
			t:SetPoint("LEFT", win.tabs[i - 1], "RIGHT", 3, 0)
		end
		TabText(t, text)
		t:SetScript("OnClick", function(self) SelectTab(self:GetID()) end)
		win.tabs[i] = t
	end
	win.Tabs = win.tabs
	if PanelTemplates_SetNumTabs then pcall(PanelTemplates_SetNumTabs, win, 2) end
	if PanelTemplates_SetTab then pcall(PanelTemplates_SetTab, win, 1) end
	-- List and Categories: tabs under the window on the right (user,
	-- 2026-12-13), on a holder of their own so they are not counted among
	-- Rising and Falling.
	local db = AuctionHouseAssistantDB
	mode = type(db) == "table" and db.marketMode == "categories" and "categories" or "list"
	win.modes = CreateFrame("Frame", "JDAAMarketFrameModes", win)
	win.modes:SetSize(1, 1)
	win.modes:SetPoint("BOTTOMRIGHT")
	win.modes.Tabs = {}
	for i, text in ipairs({ "List", "Categories" }) do
		local okT, t = pcall(CreateFrame, "Button", "JDAAMarketFrameModesTab" .. i, win.modes, "PanelTabButtonTemplate")
		if not (okT and t) then
			t = CreateFrame("Button", "JDAAMarketFrameModesTab" .. i, win.modes, "UIPanelButtonTemplate")
			t:SetSize(100, 22)
		end
		t:SetID(i)
		TabText(t, text)
		t:SetScript("OnClick", function(self) SelectMode(self:GetID()) end)
		win.modes.Tabs[i] = t
	end
	win.modes.Tabs[2]:SetPoint("TOPRIGHT", win, "BOTTOMRIGHT", -20, 2)
	win.modes.Tabs[1]:SetPoint("RIGHT", win.modes.Tabs[2], "LEFT", -3, 0)
	if PanelTemplates_SetNumTabs then pcall(PanelTemplates_SetNumTabs, win.modes, 2) end
	if PanelTemplates_SetTab then pcall(PanelTemplates_SetTab, win.modes, mode == "categories" and 2 or 1) end
	win:SetScript("OnShow", Refresh)
	win:Hide()
	return win
end

local function Toggle()
	local w = Window()
	if w:IsShown() then
		w:Hide()
		return
	end
	w:Show()
	if not market.ready and DB() then Compute() end
	Refresh()
end

SLASH_JDAAMARKET1 = "/market"
SLASH_JDAAMARKET2 = "/jdmarket"
SlashCmdList.JDAAMARKET = function()
	local ok, err = pcall(Toggle)
	if not ok then Report("Market window", err) end
end

-- A Market button on the auction house window (user, 2026-12-08: where is
-- the window?): under it on the right, level with its tabs and drawn like
-- them (the game's own tab template, as Auctionator's tab). It is not one of
-- the window's tabs: it only opens our window. On a holder of its own, so
-- the game never counts it among its tabs. Only with Auctionator, where the
-- market comes from.
local button
local function AddButton()
	if button or not AuctionHouseFrame then return end
	if not (Auctionator and Auctionator.API) then return end
	local holder = CreateFrame("Frame", nil, AuctionHouseFrame)
	holder:SetAllPoints()
	local ok
	ok, button = pcall(CreateFrame, "Button", "JDAAMarketTab", holder, "AuctionHouseFrameDisplayModeTabTemplate")
	if ok and button then
		button:SetText("Market")
		if PanelTemplates_TabResize then PanelTemplates_TabResize(button, 20, nil, 70) end
		if PanelTemplates_DeselectTab then PanelTemplates_DeselectTab(button) end
		-- The game's Buy tab sits 28 below the window's bottom, 20 in.
		button:SetPoint("BOTTOMRIGHT", AuctionHouseFrame, "BOTTOMRIGHT", -20, -28)
	else
		button = CreateFrame("Button", nil, holder, "UIPanelButtonTemplate")
		button:SetSize(100, 24)
		button:SetPoint("TOPRIGHT", AuctionHouseFrame, "BOTTOMRIGHT", -6, -2)
		button:SetText("Market")
	end
	button:SetScript("OnClick", function()
		local ok, err = pcall(Toggle)
		if not ok then Report("Market window", err) end
	end)
	button:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText("Market moves")
		GameTooltip:AddLine("Items whose price and supply moved, from Auctionator's scans. Also: /market", 1, 1, 1, true)
		GameTooltip:Show()
	end)
	button:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

-- ------------------------------------------------------------ start
local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("GET_ITEM_INFO_RECEIVED")
local namesDue = false
ev:SetScript("OnEvent", function(_, event, name)
	if event == "ADDON_LOADED" then
		if name == "Blizzard_AuctionHouseUI" then
			-- Its categories now there: the boxes by them.
			view.dirty = true
			if Refresh then Refresh() end
			local ok, err = pcall(AddButton)
			if not ok then Report("Market button", err) end
		end
		return
	end
	if event == "GET_ITEM_INFO_RECEIVED" then
		-- Names come in one by one: the list redrawn once for a batch.
		if win and win:IsShown() and not namesDue then
			namesDue = true
			C_Timer.After(0.3, function()
				namesDue = false
				-- The order by name, or an item still under Other, may change
				-- with the names in.
				if sortKey == "name" or (mode == "categories" and view.classPending) then view.dirty = true end
				Refresh()
			end)
		end
		return
	end
	local ok, err = pcall(HookTooltips)
	if not ok then Report("Market tooltips", err) end
	-- The auction house UI may have loaded before us.
	ok, err = pcall(AddButton)
	if not ok then Report("Market button", err) end
	-- A minimap button with the window's coins (user, 2026-12-08), beside
	-- the Quests for you one; only with Auctionator, where the market is from.
	if Auctionator and Auctionator.API and ns.MinimapButton then
		ok, err = pcall(function()
			AuctionHouseAssistantDB = type(AuctionHouseAssistantDB) == "table" and AuctionHouseAssistantDB or {}
			local db = AuctionHouseAssistantDB
			db.marketMinimap = type(db.marketMinimap) == "table" and db.marketMinimap or {}
			ns.MinimapButton({
				key = "JDAAMarket", global = "JDAAMarketMinimapButton",
				icon = "Interface\\Icons\\INV_Misc_Coin_01",
				title = "Market moves", hint = "Click: items whose price and supply moved (/market)",
				onClick = function()
					local okT, errT = pcall(Toggle)
					if not okT then Report("Market window", errT) end
				end,
				db = db.marketMinimap, pos = 200,
			})
		end)
		if not ok then Report("Market minimap button", err) end
	end
	local api = Auctionator and Auctionator.API and Auctionator.API.v1
	if api and api.RegisterForDBUpdate then
		ok, err = pcall(api.RegisterForDBUpdate, CALLER, function()
			local okU, errU = pcall(OnDBUpdate)
			if not okU then Report("Market update", errU) end
		end)
		if not ok then Report("Market register", err) end
	end
end)

end)
