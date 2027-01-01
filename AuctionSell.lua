-- Auction house, Sell tab (user, 2026-12-07).
--  * Gear: the game lists every auction of the item you sell whatever its
--    suffix ("of the Eagle", "of the Monkey") or item level, so its count and
--    the price it puts in can come from other variants. Here the list shows
--    first the auctions exactly like yours (same name with its suffix, same
--    item level), then a gold line (no text), then the other variants in the
--    game's order: for when there are none or few. The price put in for you
--    is one step under the median (AutoPrice), once all auctions are in.
--    None exactly like yours: first the variants with your item's main stat
--    at the same value ("+7 Stamina"), and the prices go by them (user,
--    2026-12-25: by every variant they were random).
--  * Everything you sell, gear and stacks alike: a panel beside the window,
--    on its right: how many are on sale, the lowest price and the median, in
--    coins, one under another; for gear the exact ones, a gap, then the
--    other variants. A few cheapest auctions far under the rest (dumps) in
--    red, then "Lowest normal", the first one above them; "Price put in" and
--    "Your markup" take the cheapest of all as the lowest (user, 2026-12-28),
--    with a choice of its own for the normal one. The median is always of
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
-- Run once the saved settings are read, not at all while turned off (Guard.lua).
ns.Run(function()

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
-- 250 (user, 2026-12-21): "Median, a step under" and its price button fit
-- side by side in "Price put in"; 286 (2026-12-28): "Lowest normal, a step
-- under" does; 320: in the larger letters of the heads; 410 (2026-12-30): a
-- table, with how many there are at the price between them.
local PANEL_W, PAD, ROW_GAP, GROUP_GAP = 410, 10, 4, 10
local NUM_FONT = _G.Number13FontWhite and "Number13FontWhite" or "GameFontHighlight"
-- Each column only as wide as its widest number needs (user, 2026-12-30: as
-- wide as two digits, there was a hole before a "3"). The room before a column:
-- the gold coin fills its square, so more after it.
local COINS = { c = 4, s = 7 }
-- sums: a list; how wide its copper and its silver are, and all of it.
function COINS.Measure(sums)
	local m = COINS.ruler
	if not m then
		m = UIParent:CreateFontString(nil, "OVERLAY", NUM_FONT)
		m:Hide()
		COINS.ruler = m
	end
	local w = { c = 0, s = 0, g = 0 }
	for _, sum in ipairs(sums) do
		local g, s, c = CoinParts(sum)
		for kind, text in pairs({ g = g or "", s = s or "", c = c }) do
			m:SetText(text)
			w[kind] = math.max(w[kind], text ~= "" and math.ceil(m:GetStringWidth()) or 0)
		end
	end
	w.all = w.c + (w.s > 0 and w.s + COINS.c or 0) + (w.g > 0 and w.g + COINS.s or 0)
	return w
end
local FONTS = {
	head = "GameFontNormal", label = "GameFontHighlight", value = "GameFontHighlight",
	g = NUM_FONT, s = NUM_FONT, c = NUM_FONT,
}
local panel
local hist -- the price history beside it (HistPanel)
-- Its X clicked: no history until Sell is left and opened again (user,
-- 2026-12-20).
local histClosed = false

-- Each panel in a window of its own with a title (Look.lua), its content in a
-- frame inside: p.shell is shown and hidden, p stays shown inside it.
local SHELL_GAP = ns.SHELL_GAP -- no empty space between them (user, 2026-12-08)
-- One group only (stacks; gear with only exact ones or only other variants):
-- both panels half as tall (user, 2026-12-08: the lower half stood empty).
local half = false
-- Half: the panel only as tall as its rows (user, 2026-12-20: the empty
-- space under them); ShowPanel sets it. The history keeps half the window.
local fitH
local modeBox -- "Price put in", under the panel (ModeBox)
local markupBox -- "Your markup", under that (MarkupBox)

local SetHalf, PanelHeight, HistHeight, ArrangeHist -- below
-- key: where Move.lua keeps its place once it is dragged loose.
local function Shell(p, anchor, width, title, key)
	local a = anchor.shell or anchor -- the window, or the frame on its right
	local shell = ns.AHShell(a, title)
	-- As tall as the auction house window (user, 2026-12-08).
	-- Beside the window: as tall as it. The history: where ArrangeHist
	-- finds room for it.
	local function Attach()
		if a == AuctionHouseFrame then
			shell:ClearAllPoints()
			shell:SetPoint("TOPLEFT", a, "TOPRIGHT", SHELL_GAP, 0)
			shell:SetHeight(PanelHeight())
		else
			ArrangeHist()
		end
	end
	shell.attach = Attach
	Attach()
	shell:SetWidth(width + ns.SHELL_L + ns.SHELL_R)
	p:SetParent(shell)
	ns.AHInset(p, shell)
	p.shell = shell
	shell:Hide()
	if ns.MoveShell then
		local ok, err = pcall(ns.MoveShell, shell, key,
			function()
				Attach()
				if p == panel then SetHalf(half) end
			end,
			function() return a == AuctionHouseFrame and PanelHeight() or HistHeight() end,
			key == "history")
		if not ok then Report("Panel dragging", err) end
	end
end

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
	Shell(panel, AuctionHouseFrame, PANEL_W, "On sale now", "sale")
	panel.pools = { head = {}, label = {}, value = {}, g = {}, s = {}, c = {} }
	return panel
end

-- The panel's frame: as tall as the window, or half.
function PanelHeight()
	local total = AuctionHouseFrame and AuctionHouseFrame:GetHeight() or 0
	return fitH or (half and math.floor(total / 2) or total)
end

-- The history's frame: as tall as the window, or half.
function HistHeight()
	local total = AuctionHouseFrame and AuctionHouseFrame:GetHeight() or 0
	return half and math.floor(total / 2) or total
end

-- Full height or half: the panel's frame from the window's top down; the
-- history beside it follows (its frame hangs on this one's top and bottom).
-- Dragged loose (Move.lua): where it is, only its height set; the history,
-- loose too, as tall as it.
function SetHalf(h)
	half = h and true or false
	local s = Panel().shell
	if s.loose then
		s:SetHeight(PanelHeight())
	else
		s:ClearAllPoints()
		s:SetPoint("TOPLEFT", AuctionHouseFrame, "TOPRIGHT", SHELL_GAP, 0)
		s:SetHeight(PanelHeight())
	end
	if hist then
		local hs = hist.shell
		if not hs.loose and hs.attach then hs.attach() else hs:SetHeight(HistHeight()) end
	end
end

-- Where the price history goes (user, 2026-12-20: three frames did not fit
-- on the screen, "On sale now" over the history). The auction house window
-- moves to the left edge of the screen, at the height it stands, and the
-- history goes:
--  * beside "On sale now", when it fits there: on the screen, clear of the
--    open bags;
--  * else under the window, below its tabs, at its left;
--  * no room there either: the window up to the top left corner, the
--    history under it.
-- The history gone: the window back where it was (Move.lua, ns.AHAuto).
-- Dragged loose, or the window dragged: each left where it is put.
local HIST_UNDER_GAP = 2 -- under the tabs
local homeTop -- the window's top when the history came, kept while it shows

-- A frame's left, right, top, bottom in the units of a frame of effective
-- scale k.
local function Rect(fr, k)
	local l, r, t, b = fr:GetLeft(), fr:GetRight(), fr:GetTop(), fr:GetBottom()
	if not (l and r and t and b) then return nil end
	k = fr:GetEffectiveScale() / k
	return { l * k, r * k, t * k, b * k }
end

local function Bags(k)
	local out = {}
	local function Add(fr)
		if fr and fr.IsShown and fr:IsShown() then
			local q = Rect(fr, k)
			if q then out[#out + 1] = q end
		end
	end
	Add(_G.ContainerFrameCombinedBags)
	for i = 1, (NUM_CONTAINER_FRAMES or 13) do Add(_G["ContainerFrame" .. i]) end
	return out
end

local function Clear(l, r, t, b, rects)
	for _, q in ipairs(rects) do
		if l < q[2] and r > q[1] and t > q[4] and b < q[3] then return false end
	end
	return true
end

-- How far the window's tabs hang under it (the game's, Auctionator's...).
local function TabsDrop(f)
	local fb = f:GetBottom()
	if not fb then return 0 end
	local low, ours = fb, {}
	if panel then ours[panel.shell] = true end
	if hist then ours[hist.shell] = true end
	if modeBox then ours[modeBox] = true end
	for _, c in ipairs({ f:GetChildren() }) do
		if not ours[c] and not (c.IsForbidden and c:IsForbidden()) and c:IsShown() then
			local t, b = c:GetTop(), c:GetBottom()
			if t and b and t <= fb + 12 and t > fb - 60 and b < low then low = b end
		end
	end
	return fb - low
end

function ArrangeHist()
	local hs = hist and hist.shell
	local f = AuctionHouseFrame
	local s = panel and panel.shell
	if not (hs and f and s) then return end
	hs:SetHeight(HistHeight())
	if hs.loose then return end
	local function Beside()
		hs:ClearAllPoints()
		hs:SetPoint("TOPLEFT", s, "TOPRIGHT", SHELL_GAP, 0)
	end
	if not hs:IsVisible() then Beside() return end
	local fl, ft, fh = f:GetLeft(), f:GetTop(), f:GetHeight()
	local sl, st = s:GetLeft(), s:GetTop()
	if not (fl and ft and sl and st) then Beside() return end
	local fes = f:GetEffectiveScale()
	local ues = UIParent:GetEffectiveScale()
	local W, H = UIParent:GetWidth() * ues / fes, UIParent:GetHeight() * ues / fes
	local bags = Bags(fes)
	local hw, hh = hs:GetWidth(), HistHeight()
	-- The window moved by us, or where it is (dragged since it opened).
	local free = ns.AHAuto and not (ns.AHDragged and ns.AHDragged())
	homeTop = homeTop or ft
	local left, top = 0, homeTop
	if not free then left, top = fl, ft end
	local function Move()
		if free then ns.AHAuto(left, top) end
	end
	-- Beside "On sale now" ("On sale now" goes with the window unless loose).
	if not s.loose then sl, st = sl + left - fl, st + top - ft end
	-- First under the column, below "Your markup" (user, 2026-12-21: "put
	-- it here"), its left edge on the column's.
	local low = s
	for _, b in ipairs({ modeBox, markupBox }) do
		if b and b:IsShown() then low = b end
	end
	local lb = low:GetBottom()
	if lb then
		local ut = lb - SHELL_GAP + (s.loose and 0 or (top - ft))
		if sl + hw <= W and ut - hh >= 0 and Clear(sl, sl + hw, ut, ut - hh, bags) then
			Move()
			hs:ClearAllPoints()
			hs:SetPoint("TOPLEFT", low, "BOTTOMLEFT", 0, -SHELL_GAP)
			return
		end
	end
	-- Else beside it.
	local l = sl + s:GetWidth() + SHELL_GAP
	if l + hw <= W and Clear(l, l + hw, st, st - hh, bags) then
		Move()
		Beside()
		return
	end
	-- Under the window, below its tabs.
	local drop = TabsDrop(f) + HIST_UNDER_GAP
	local ht = top - fh - drop
	if free and (ht - hh < 0 or not Clear(left, left + hw, ht, ht - hh, bags)) then top = H end
	Move()
	hs:ClearAllPoints()
	hs:SetPoint("TOPLEFT", f, "BOTTOMLEFT", 0, -drop)
end

local function Take(p, kind, used)
	used[kind] = used[kind] + 1
	local s = p.pools[kind][used[kind]]
	if not s then
		s = p:CreateFontString(nil, "OVERLAY", FONTS[kind])
		s:SetJustifyH((kind == "head" or kind == "label") and "LEFT" or "RIGHT")
		if kind == "head" then
			ns.Look.Big(s)
			s:SetWidth(PANEL_W - 2 * PAD)
			s:SetTextColor(unpack(ns.Look.GOLD))
		end
		p.pools[kind][used[kind]] = s
	end
	s:ClearAllPoints()
	s:Show()
	return s
end

-- ------------------------------------------------------------ your price in the list
-- Where the price in the Sell field stands among the auctions (user, 2026-12-30):
-- a green frame around the rows at that very price, else a green line between
-- the rows it would go in. By the field, so a typed price shows its place too.
-- mark.on[list]: { first, last } rows in the frame | { above = row } | { below = row }.
local mark = { on = {}, SIZE = 2, COLOR = { 0.3, 1, 0.3, 0.95 } }

function mark.ListOf(owner)
	if owner == sell then return sell:GetItemSellList() end
	return owner and owner.GetCommoditiesSellList and owner:GetCommoditiesSellList()
end

-- price(i): the price of row i, nil for none (a bid alone); rows from..to, the
-- cheapest first, or the dearest (gear: the column's head turns the order).
function mark.Find(amount, from, to, price)
	if not (amount and amount > 0) then return nil end
	local first, last, above, below
	local a, z
	for i = from, to do a = a or price(i) end
	for i = to, from, -1 do z = z or price(i) end
	local down = a and z and a > z
	for i = from, to do
		local v = price(i)
		if v and v > 0 then
			if v == amount then
				first, last = first or i, i
			elseif first or down and v < amount or not down and v > amount then
				above = i
				break
			end
			below = i
		end
	end
	if first then return { first = first, last = last } end
	if above then return { above = above } end
	return below and { below = below } or nil
end

function mark.Row(frame, i, m)
	local t = frame.ahaMark
	local boxed = m and m.first and i >= m.first and i <= m.last
	local top = m and (boxed and i == m.first or m.above == i)
	local bottom = m and (boxed and i == m.last or m.below == i)
	if not t then
		if not (boxed or top or bottom) then return end
		t = {}
		for _, k in ipairs({ "top", "bottom", "left", "right" }) do
			t[k] = frame:CreateTexture(nil, "OVERLAY", nil, 7)
			t[k]:SetColorTexture(unpack(mark.COLOR))
		end
		t.top:SetHeight(mark.SIZE)
		t.bottom:SetHeight(mark.SIZE)
		t.bottom:SetPoint("BOTTOMLEFT", 2, 0)
		t.bottom:SetPoint("BOTTOMRIGHT", -2, 0)
		t.left:SetWidth(mark.SIZE)
		t.left:SetPoint("TOPLEFT", 2, 0)
		t.left:SetPoint("BOTTOMLEFT", 2, 0)
		t.right:SetWidth(mark.SIZE)
		t.right:SetPoint("TOPRIGHT", -2, 0)
		t.right:SetPoint("BOTTOMRIGHT", -2, 0)
		frame.ahaMark = t
	end
	-- A line lies on the edge between two rows, a frame inside its own; over
	-- the first row there is nothing: inside it.
	local y = top and not boxed and i > 1 and mark.SIZE / 2 or 0
	t.top:ClearAllPoints()
	t.top:SetPoint("TOPLEFT", 2, y)
	t.top:SetPoint("TOPRIGHT", -2, y)
	t.top:SetShown(top and true or false)
	t.bottom:SetShown(bottom and true or false)
	t.left:SetShown(boxed and true or false)
	t.right:SetShown(boxed and true or false)
end

-- m nil: no mark. The rows on screen at once, those scrolled in by Watch.
function mark.Set(owner, m)
	local l = mark.ListOf(owner)
	local sb = l and l.ScrollBox
	if not sb then return end
	mark.on[l] = m
	if not (sb.HasView and sb:HasView()) then return end
	sb:ForEachFrame(function(frame, i) mark.Row(frame, i, m) end)
end

function mark.Watch(l)
	if not (l and l.ScrollBox) then return end
	ScrollUtil.AddInitializedFrameCallback(l.ScrollBox, function(_, frame, i)
		mark.Row(frame, i, mark.on[l])
	end, mark, false)
end

-- After a click on a price: the list scrolled to the mark when it is out of sight.
function mark.Reveal(owner)
	local l = mark.ListOf(owner)
	local m, sb = l and mark.on[l], l and l.ScrollBox
	local i = m and (m.first or m.above or m.below)
	if not (i and sb and sb.HasView and sb:HasView()) then return end
	local from, to = sb:GetDataIndexBegin(), sb:GetDataIndexEnd()
	if from and to and (i <= from and i > 1 or i < from or i >= to) then
		sb:ScrollToElementDataIndex(i, ScrollBoxConstants.AlignCenter)
	end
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
-- The lowest is the cheapest on sale, dumps too (user, 2026-12-28: 1g 50s was
-- called the lowest with 69s on top of the list); a step under the lowest
-- that is not a dump is a choice of its own.
-- Listed from the cheapest up. For the whole account:
-- AuctionHouseAssistantGlobal.ahPriceMode. Chosen with the radio buttons under the
-- panel.
local MODES = {
	{ "underLow", "Lowest, a step under" },
	{ "low", "Lowest" },
	{ "underNormal", "Lowest normal, a step under" },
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

-- What a mode puts in. p: { median, low = the cheapest on sale, lowOwn = it
-- is yours (then not undercut), normal = the lowest that is not a dump (as
-- the panel's "Lowest normal"), normalOwn }. Nil: no such price.
local function ModePrice(mode, p)
	local median, low, lowOwn = p.median, p.low, p.lowOwn
	if mode == "low" then return low and low > 0 and low or nil end
	if mode == "underNormal" then low, lowOwn = p.normal, p.normalOwn end
	if mode == "underLow" or mode == "underNormal" then
		if not (low and low > 0) then return nil end
		return lowOwn and low or Under(low)
	end
	if mode == "atMedian" then
		if not (median and median > 0) then return nil end
		-- whole silver where the auction house takes no copper
		local v = median - median % Step()
		return v > 0 and v or median
	end
	return median and median > 0 and Under(median) or nil
end

-- Without a lowest: by the median.
local function AutoPrice(owner, full, itemID, p)
	local median = p.median
	if auto[owner] or not (full and itemID and median and median > 0) then return end
	-- Results of the item in the frame, not of the one before it.
	if ItemIDOf(owner) ~= itemID then return end
	auto[owner] = true
	local v = ModePrice(PriceMode(), p) or Under(median)
	if owner.PriceInput:GetAmount() ~= v then SetPrice(owner, v) end
end

-- The price buttons in "Price put in" (ModeBox).
local BTN_H, BTN_INSET = 22, 6

-- entries: { head = text, count = text } | { label = text, money = copper }
--        | { label = text, value = text } | { line = true }
--        | { gap = true } (between groups) | { gap = pixels }
--        | { section = i }: group i, under the one before, a line between;
--        a row may carry color = { r, g, b }.
-- entries.layout: Layout()'s answer, the same the chart beside goes by.
-- Every button in the panel is as wide as the widest needs.
-- Shows the panel for the Sell frame "owner"; no entries: hidden.
local Divider -- below, with the history

-- How wide a coin icon is in a sum's font (the sums' digits end that far
-- short of the column's right edge).
local function CoinW(str)
	local m = str.coinM
	if not m then
		m = str:GetParent():CreateFontString(nil, "OVERLAY")
		m:Hide()
		str.coinM = m
	end
	local font, size, flags = str:GetFont()
	if font then m:SetFont(font, size, flags) end
	m:SetText(ICON.c)
	return m:GetStringWidth()
end

-- A thin upright line between the names and the sums of each group, halfway
-- between the widest name and the leftmost sum; down from the heading when
-- the heading's name is clear of it, else from the row under it.
local function Columns(p, blocks, labelW, valueL)
	p.vlines = p.vlines or {}
	local n = 0
	if valueL and labelW > 0 then
		local x = math.floor((PAD + labelW + valueL) / 2 + 0.5)
		for _, b in ipairs(blocks) do
			if b.bottom and b.bottom < b.body then
				n = n + 1
				local t = p.vlines[n]
				if not t then
					t = p:CreateTexture(nil, "ARTWORK")
					t:SetColorTexture(unpack(ns.Look.DIM))
					t:SetWidth(1)
					p.vlines[n] = t
				end
				local top = (PAD + b.headW + 4 < x) and b.top or b.body
				t:ClearAllPoints()
				t:SetPoint("TOPLEFT", p, "TOPLEFT", x, top)
				t:SetPoint("BOTTOMLEFT", p, "TOPLEFT", x, b.bottom + ROW_GAP)
				t:Show()
			end
		end
	end
	for i = n + 1, #p.vlines do p.vlines[i]:Hide() end
end
local function ShowPanel(owner, entries)
	local p = Panel()
	if not (owner and owner:IsShown() and entries and #entries > 0) then
		if p.owner == owner then p.shell:Hide() end
		return
	end
	p.owner = owner
	-- the sums' columns, each group's its own
	local cols, sums = {}, {}
	for i, e in ipairs(entries) do
		if e.head or e.section then sums = {} end
		if e.money then sums[#sums + 1] = e.money end
		cols[i] = sums
	end
	for i, list in ipairs(cols) do
		if not list.w then list.w = COINS.Measure(list) end
		cols[i] = list.w
	end
	local layout = entries.layout
	local used, y, section, sec, lines
	-- The columns (user, 2026-12-20: a line between names and sums): per
	-- heading a block { top, headW, body, bottom }; the widest name and the
	-- leftmost sum, from the panel's left.
	local blocks, cur, labelW, valueL
	local W = p:GetWidth() or PANEL_W
	if W <= 0 then W = PANEL_W end
	local function Sum(str, right)
		local l = W + right - str:GetStringWidth()
		if not valueL or l < valueL then valueL = l end
	end
	-- extra: per section, pixels added between its rows.
	local function Lay(extra)
		used = { head = 0, label = 0, value = 0, g = 0, s = 0, c = 0 }
		y, section, sec, lines = -PAD, 0, {}, {}
		blocks, cur, labelW, valueL = {}, nil, 0, nil
		for ei, e in ipairs(entries) do
			if e.section then
				-- One group under another, a line between (user, 2026-12-21:
				-- level with its chart left empty space; the chart is
				-- often under the window now).
				if e.section > 1 then
					lines[#lines + 1] = y - GROUP_GAP / 2
					cur = nil
				end
				y = y - (e.section > 1 and GROUP_GAP or 0)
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
				cur = nil
			elseif e.line then
				-- a thin line between two rows
				cur = nil
				lines[#lines + 1] = y - 1
				y = y - 2 - ROW_GAP
			elseif e.head then
				local s = Take(p, "head", used)
				s:SetJustifyH("LEFT")
				s:SetPoint("TOPLEFT", PAD, y)
				s:SetText(e.head)
				local h = s:GetStringHeight()
				-- How many: "x14", the number over the copper coins, the x
				-- over the copper sums' digits (user, 2026-12-20).
				if e.count then
					local n = Take(p, "value", used)
					n:SetFontObject(NUM_FONT) -- as the copper sums' digits
					n:SetText(e.count)
					n:SetTextColor(unpack(ns.Look.GOLD))
					local right = -PAD
					n:SetPoint("TOPRIGHT", right, y)
					local x = Take(p, "value", used)
					x:SetFontObject(NUM_FONT)
					x:SetText("00") -- two copper digits wide
					local digits = x:GetStringWidth()
					x:SetText("x")
					x:SetTextColor(unpack(ns.Look.GOLD))
					local xr = -PAD - CoinW(x) - (digits - x:GetStringWidth()) / 2
					xr = math.min(xr, right - n:GetStringWidth() - 3)
					x:SetPoint("TOPRIGHT", xr, y)
					Sum(x, xr)
					h = math.max(h, n:GetStringHeight())
				end
				blocks[#blocks + 1] = { top = y, headW = s:GetStringWidth() }
				cur = blocks[#blocks]
				y = y - h - ROW_GAP
				cur.body = y
			else
				local r, g, b = 1, 1, 1
				if e.color then r, g, b = e.color[1], e.color[2], e.color[3] end
				local l = Take(p, "label", used)
				l:SetPoint("TOPLEFT", PAD, y)
				l:SetText(e.label)
				l:SetTextColor(r, g, b)
				labelW = math.max(labelW, l:GetStringWidth())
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
							Sum(s, right)
						end
						if kind ~= "g" then right = right - cols[ei][kind] - COINS[kind] end
					end
				else
					local v = Take(p, "value", used)
					v:SetFontObject(FONTS.value)
					v:SetPoint("TOPRIGHT", -PAD, y)
					v:SetText(e.value or "")
					v:SetTextColor(r, g, b)
					h = math.max(h, v:GetStringHeight())
					Sum(v, -PAD)
				end
				y = y - h - ROW_GAP
				if cur then cur.bottom = y end
			end
			if sec[section] then sec[section].finish = y end
		end
	end
	-- As tall as its rows, always (user, 2026-12-20, 2026-12-21: the empty
	-- space under them).
	Lay({})
	for kind, pool in pairs(p.pools) do
		for i = used[kind] + 1, #pool do pool[i]:Hide() end
	end
	Columns(p, blocks, labelW, valueL)
	local ys = {}
	for _, d in ipairs(lines) do ys[#ys + 1] = d end
	Divider(p, ys)
	fitH = ns.SHELL_T + ns.SHELL_B + PAD - y
	p.shell:SetHeight(fitH)
	p.shell:Show()
end

-- ------------------------------------------------------------ gear: exact or not
-- Result indices of the current list, split; on = shown split (gear only).
-- first: the group on top, exact or alike; near: the heading of the alike
-- ones ("+7 Stamina"), only when none is exact and some are alike.
local view = { on = false, gear = false, full = true, n = -1, exact = {}, other = {}, alike = {} }
view.first = view.exact
-- The list row with the gold line on its top: the first other variant, when
-- there are both exact ones and others. No row of its own, no text in it
-- (user, 2026-12-07): the counts are in the panel.
local lineIndex
-- Buyouts only (an auction with a bid alone is not a price anyone paid), sorted.
local exactP, otherP, allP, alikeP = {}, {}, {}, {}
-- Prices at which one of your own auctions is listed: not undercut (price -> true).
local exactOwn, otherOwn, allOwn, alikeOwn = {}, {}, {}, {}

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
			link = C_Item.GetItemLink(loc),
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

-- The main stat of an item (user, 2026-12-25): the biggest of the five,
-- resistances and the rest not counted; two as big as each other: both.
-- MainStats(link): { { stat, value }, ... } and its heading ("+7 Stamina").
-- HasStats(link, main): it has them all at the same values.
local MainStats, HasStats
do
	local STATS = { "STRENGTH", "AGILITY", "STAMINA", "INTELLECT", "SPIRIT" }
	local known = {} -- link -> { STAMINA = 7 }; {}: read, has none

	-- "%c%d Stamina" as a pattern, in the client's language.
	local patterns
	local function Patterns()
		if patterns then return patterns end
		patterns = {}
		for _, stat in ipairs(STATS) do
			local list = {}
			local fmt, short = _G["ITEM_MOD_" .. stat], _G["ITEM_MOD_" .. stat .. "_SHORT"]
			if type(fmt) == "string" then
				local pat = fmt:gsub("%%%d?%$?c", "\1"):gsub("%%%d?%$?[ds]", "\2")
				pat = pat:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")
				pat = pat:gsub("\1", "%%+"):gsub("\2", "(%%d+)")
				if pat:find("(%d+)", 1, true) then list[1] = "^" .. pat .. "$" end
			end
			if type(short) == "string" then
				list[#list + 1] = "^%+(%d+) " .. short:gsub("%p", "%%%0") .. "$"
			end
			patterns[stat] = list
		end
		return patterns
	end

	-- Off the item's tooltip: what you see, the suffix's stats included.
	-- Second answer: the tooltip was there.
	local function FromTooltip(link)
		local data = C_TooltipInfo and C_TooltipInfo.GetHyperlink and C_TooltipInfo.GetHyperlink(link)
		local out, lines = {}, data and data.lines
		for _, line in ipairs(lines or {}) do
			local text = line.leftText
			if type(text) == "string" then
				text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("%s+$", "")
				for stat, list in pairs(Patterns()) do
					for _, pat in ipairs(list) do
						local v = tonumber((text:match(pat)))
						if v then
							out[stat] = (out[stat] or 0) + v
							break
						end
					end
				end
			end
		end
		return out, lines and #lines > 1
	end

	local function FromGame(link)
		local fn = C_Item and C_Item.GetItemStats or _G.GetItemStats
		local t = fn and fn(link)
		local out = {}
		for _, stat in ipairs(STATS) do
			local v = type(t) == "table" and t["ITEM_MOD_" .. stat .. "_SHORT"]
			if type(v) == "number" and v > 0 then out[stat] = v end
		end
		return out
	end

	local function StatsOf(link)
		if not link then return nil end
		if known[link] then return known[link] end
		local ok, out, there = pcall(FromTooltip, link)
		if not ok or not next(out) then
			local ok2, more = pcall(FromGame, link)
			if ok2 and next(more) then
				out = more
			elseif not (ok and there) then
				return nil -- not in yet: read again next time
			end
		end
		known[link] = out
		return out
	end

	function MainStats(link)
		local stats = StatsOf(link)
		if not (stats and next(stats)) then return nil end
		local top = 0
		for _, v in pairs(stats) do top = math.max(top, v) end
		local main, names = {}, {}
		for _, stat in ipairs(STATS) do
			if stats[stat] == top then
				main[#main + 1] = { stat, top }
				names[#names + 1] = ("+%d %s"):format(top, _G["ITEM_MOD_" .. stat .. "_SHORT"] or stat)
			end
		end
		return main, table.concat(names, ", ")
	end

	function HasStats(link, main)
		local stats = StatsOf(link)
		if not stats then return false end
		for _, m in ipairs(main) do
			if stats[m[1]] ~= m[2] then return false end
		end
		return true
	end
end

-- None exactly like yours: the others with its main stat at the same value
-- into a group of their own (view.alike), out of the other variants.
local function SplitAlike(key, t)
	local main, text = MainStats(t.link)
	if not main then return end
	local rest = {}
	for _, i in ipairs(view.other) do
		local r = C_AuctionHouse.GetItemSearchResultInfo(key, i)
		local into = r and HasStats(r.itemLink, main) and view.alike or rest
		into[#into + 1] = i
	end
	if #view.alike == 0 then return end
	view.near, view.first, view.other = text, view.alike, rest
	wipe(otherP)
	wipe(otherOwn)
	for _, g in ipairs({ { view.alike, alikeP, alikeOwn }, { rest, otherP, otherOwn } }) do
		for _, i in ipairs(g[1]) do
			local r = C_AuctionHouse.GetItemSearchResultInfo(key, i)
			local price = r and r.buyoutAmount
			if price and price > 0 then
				g[2][#g[2] + 1] = price
				g[3][price] = g[3][price] or r.containsOwnerItem or nil
			end
		end
	end
end

-- Prices of every item listed in the item Sell frame; the split for gear.
local function Build()
	view.on, view.gear, view.full, view.n, lineIndex = false, false, true, -1, nil
	view.near, view.first = nil, view.exact
	wipe(view.exact)
	wipe(view.other)
	wipe(view.alike)
	wipe(exactP)
	wipe(otherP)
	wipe(alikeP)
	wipe(alikeOwn)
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
	if gear and #view.exact == 0 then SplitAlike(key, t) end
	table.sort(exactP)
	table.sort(alikeP)
	table.sort(otherP)
	table.sort(allP)
	-- Split only when both groups are there: else the game's order is the same.
	if not gear or #view.first == 0 or #view.other == 0 then return end
	view.on = true
	lineIndex = #view.first + 1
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
	local nFirst = #view.first
	local idx = i <= nFirst and view.first[i] or view.other[i - nFirst]
	return idx and C_AuctionHouse.GetItemSearchResultInfo(key, idx) or nil
end

-- The lowest that is not a dump, as the panel's "Lowest normal": of the exact
-- ones, else of the alike, else of the other variants.
local function GearLow()
	local low
	if exactP[1] then
		low = NormalLow(exactP)
	end
	if not low and alikeP[1] then
		low = NormalLow(alikeP)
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
		for _, group in ipairs({ view.first, view.other }) do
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

-- A group: "Exactly like yours  x4", then Lowest and Median, the sums one
-- under another. The few cheapest far under the rest (dumps, NormalLow) get
-- a red row of their own, and Lowest is then the first one above them (user, 2026-12-07).
-- head: its name; count: how many, on the right as "x14" (user,
-- 2026-12-20: the number in the prices' column, not in the name).
-- Returns the lowest that is not a dump, the median, your price against the
-- cheapest of all (for "Your markup", MarkupBox), and the prices to put in
-- (ModePrice), with how many there are at each price (at).
local function Group(e, head, count, prices, own, median, price)
	e[#e + 1] = { head = head, count = count }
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
	-- Its prices to put in: in "Price put in", by each choice (user,
	-- 2026-12-20: the two places said the same); yours against the lowest
	-- under them, in "Your markup".
	local first, at = prices[1], {}
	for _, v in ipairs(prices) do at[v] = (at[v] or 0) + 1 end
	return low, median, Versus(price, first),
		{ median = median, low = first, lowOwn = own[first], normal = low, normalOwn = low and own[low], at = at }
end

-- ------------------------------------------------------------ price history
-- Every full look at an item in the Sell tab is kept (user, 2026-12-08):
-- for each group its count, lowest (not a dump) and median, with the time.
-- No expiry. Per realm and faction (each has an auction house of its own),
-- for the whole account. A look within an hour of the last one replaces
-- it, so reopening the tab does not pile up copies.
-- A snapshot: { time, count, lowest, median, count, lowest, median... },
-- false for a price the group did not have. Gear: exact, other variants,
-- those with its main stat (since 2026-12-25; not in older ones).
local REPLACE_WITHIN = 3600 -- seconds

local function House()
	return (GetRealmName() or "?") .. "|" .. (UnitFactionGroup("player") or "?")
end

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
	local house = House()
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
	-- the bags' prices go by it (AuctionHouseAssistant_Price)
	if BagAssistant_Refresh then pcall(BagAssistant_Refresh) end
end

-- ------------------------------------------------------------ the whole auction house
-- Opening the auction house asks for all its auctions in one request (user,
-- 2026-12-28), and from them comes for every item: its lowest price, its
-- median, and how many are on sale at just those prices. One cheap piece can
-- be an accident, twenty are the price. The game answers such a request once
-- in 15 minutes. Auctionator's own scan has only a lowest and a total.
-- Kept per house, the last request only: AuctionHouseAssistantGlobal.scan
-- [house] = { t = time, items = { [key] = "low:how many:median:how many" } }.
-- key: the item's id; of weapons and armour "id:name", a suffix is an item of
-- its own. Here the median is a price somebody asks, not halfway between two.
local ASK_EVERY = 15 * 60 -- seconds
-- The first request in a long time is often not answered at all; the next one,
-- after three minutes, is (the old AuctionAssistant's scans, 2026-12-12). An
-- answer takes 10 to 20 seconds, up to 90.
local ASK_AGAIN = 3 * 60 + 1
local SLICE = 6 -- milliseconds of a frame for the reading

local function IsGear(id)
	local class = select(6, C_Item.GetItemInfoInstant(id))
	return class == 2 or class == 4
end

local function BookKey(id, link)
	if not IsGear(id) then return tostring(id) end
	local name = link and NameOf(link)
	if not name or name == "" then name = C_Item.GetItemNameByID and C_Item.GetItemNameByID(id) end
	return name and name ~= "" and id .. ":" .. name or nil
end

-- at: { [price] = how many }. total: how many are on sale, when at has only the
-- cheapest of them; the median not among those: nil, the lowest, how many at it.
local function Entry(at, total)
	local prices, units = {}, 0
	for p, n in pairs(at) do
		prices[#prices + 1] = p
		units = units + n
	end
	if units == 0 then return nil end
	table.sort(prices)
	units = math.max(units, total or 0)
	local seen, median = 0, nil
	for _, p in ipairs(prices) do
		seen = seen + at[p]
		if seen * 2 >= units then median = p break end
	end
	if not median then return nil, prices[1], at[prices[1]] end
	-- not %d: the game's stops with an error above 2147483647 copper, and somebody
	-- asks more (2026-12-28: one such auction, and none of the prices was kept)
	return ("%.0f:%.0f:%.0f:%.0f"):format(prices[1], at[prices[1]], median, at[median])
end

local function Book()
	local all = type(AuctionHouseAssistantGlobal) == "table" and AuctionHouseAssistantGlobal.scan
	local book = type(all) == "table" and all[House()]
	return type(book) == "table" and type(book.items) == "table" and book.items or nil
end

-- low, how many at it, median, how many at it; nil: not in the last request
local function FromBook(id, link)
	local items = Book()
	local key = items and BookKey(id, link)
	local low, nLow, median, nMedian = (key and items[key] or ""):match("^(%d+):(%d+):(%d+):(%d+)$")
	if low then return tonumber(low), tonumber(nLow), tonumber(median), tonumber(nMedian) end
end

-- A full look at an item in Sell is newer than the last request.
local function Look(id, link, at)
	local items = Book()
	local key = items and BookKey(id, link)
	if key then items[key] = Entry(at) end
end

if C_AuctionHouse and C_AuctionHouse.ReplicateItems then
	local waiting, reading = false, false
	local had = 0 -- auctions in the answer read last
	local done, said = 0, true -- the share of it read; told of in the chat
	local Progress -- of the searches one by one, below
	local settled = {} -- [id]: has its price, or none to be had, this opening
	-- what became of the last request, to be seen in the saved file: when it was
	-- asked and answered, how many auctions, how many read, how it ended
	local function Note(key, value)
		local g = AuctionHouseAssistantGlobal
		if key == "asked" or type(g.scanNote) ~= "table" then
			local before = g.scanNote -- the one before it stays too
			if type(before) == "table" then before.before = nil end
			g.scanNote = { before = before }
		end
		g.scanNote[key] = value
	end

	-- 33000 items: put together a few a frame, the game does not stop for it.
	-- turn: a later one does away with one still at it.
	local turn = 0
	local Kept
	-- less: ids of gear some of whose auctions had no name, and are left out
	local function Done(all, count, less)
		turn = turn + 1
		local mine, items, key = turn, {}, nil
		local keys = {}
		for k in pairs(all) do keys[#keys + 1] = k end
		local n = 0
		local function Some()
			if mine ~= turn then return end
			local till = debugprofilestop() + SLICE
			while n < #keys do
				n = n + 1
				key = keys[n]
				if all[key] then items[key] = Entry(all[key]) end
				if n % 50 == 0 and debugprofilestop() > till then return C_Timer.After(0, Some) end
			end
			Kept(items, count, less)
		end
		Some()
	end
	function Kept(items, count, less)
		local g = AuctionHouseAssistantGlobal
		Note("read", count)
		if count == 0 or not next(items) then return Note("ended", "nothing read") end
		Note("ended", "kept")
		g.scan = type(g.scan) == "table" and g.scan or {}
		-- gear the answer had no name for: the prices searched for stay
		local old, at = g.scan[House()], {}
		local when = type(old) == "table" and type(old.at) == "table" and old.at or {}
		for key, entry in pairs(type(old) == "table" and type(old.items) == "table" and old.items or {}) do
			local id = tonumber(key:match("^%d+"))
			if not items[key] and settled[id] and when[id] then items[key], at[id] = entry, when[id] end
		end
		g.scan[House()] = { t = time(), items = items, at = at, less = less }
		if not said then
			said = true
			local n = 0
			for _ in pairs(items) do n = n + 1 end
			if DEFAULT_CHAT_FRAME then
				DEFAULT_CHAT_FRAME:AddMessage(("|cffffd100Auction House Assistant|r: median prices of %d items."):format(n))
			end
		end
		if BagAssistant_Refresh then pcall(BagAssistant_Refresh) end
		if RecipeAssistant_PricesChanged then pcall(RecipeAssistant_PricesChanged) end
	end

	local Read
	local again = 0 -- begun anew so many times
	function Read()
		local total = C_AuctionHouse.GetNumReplicateItems()
		local all, count, later, asked, was = {}, 0, {}, {}, {} -- was: asked for before this pass
		had, done, said = total, 0, false
		Note("answered", time())
		Note("auctions", total)
		-- one auction; false: its name is not there yet
		local function One(i)
			local _, _, n, _, _, _, _, _, _, buyout, _, _, _, _, _, _, id = C_AuctionHouse.GetReplicateItemInfo(i)
			if not (id and n and n > 0 and buyout and buyout > 0) then return end
			local key
			if IsGear(id) then
				local name = NameOf(C_AuctionHouse.GetReplicateItemLink(i))
				if not name or name == "" then
					if not asked[id] then
						asked[id] = true
						C_Item.RequestLoadItemDataByID(id)
					end
					return false
				end
				key = id .. ":" .. name
			else
				key = tostring(id)
			end
			local at = all[key]
			if not at then
				at = {}
				all[key] = at
			end
			local price = math.floor(buyout / n + 0.5)
			at[price] = (at[price] or 0) + n
			count = count + 1
		end
		local list, at, tries = nil, 0, 0 -- list nil: the first pass, all of them
		local Step
		local function Slice()
			local now = C_AuctionHouse.GetNumReplicateItems()
			if now ~= total then
				Note("changed", now)
				Note("at", list and total or at)
				if now > 0 and again < 10 then
					-- it comes in parts, or anew: from the start, in a moment
					again = again + 1
					C_Timer.After(0.5, function()
						if C_AuctionHouse.GetNumReplicateItems() > 0 then Read() else
							reading = false
							Note("ended", "gone")
						end
					end)
					return
				end
				-- gone, the auction house shut: all were read once, only some gear
				-- has no name yet; that gear is left out, some of it would be wrong
				if list then
					for key in pairs(all) do
						local id = tonumber(key:match("^%d+"))
						if asked[id] or was[id] then all[key] = nil end
					end
					for id in pairs(asked) do was[id] = true end
					Done(all, count, was)
				else
					Note("ended", "gone")
				end
				return true
			end
			local till = debugprofilestop() + SLICE
			local last = list and #list or total
			while at < last do
				at = at + 1
				local i = list and list[at] or at - 1 -- counted from 0
				if One(i) == false then later[#later + 1] = i end
				if at % 50 == 0 and debugprofilestop() > till then
					if not list then done = at / last end
					C_Timer.After(0, Step)
					return
				end
			end
			-- the gear without a name yet: again a little later, for half a minute;
			-- the rest is shown meanwhile
			tries = tries + 1
			Note("unnamed", #later)
			if later[1] and tries == 1 then Done(all, count, asked) end
			if later[1] and tries < 30 then
				list, later, at = later, {}, 0
				was, asked = asked, {}
				C_Timer.After(1, Step)
				return
			end
			Done(all, count, asked)
			return true
		end
		Step = function()
			local ok, over = pcall(Slice)
			if not ok then
				Note("ended", tostring(over))
				Report("The auction house's prices", over)
			end
			if not ok or over then reading = false end
		end
		reading = true
		Step()
	end

	-- asked by us or by another addon (Auctionator's full scan), the answer is
	-- the same, and so is the wait before the next one
	hooksecurefunc(C_AuctionHouse, "ReplicateItems", function()
		waiting = true
		AuctionHouseAssistantGlobal.lastReplicate = time()
		Note("asked", time())
	end)
	local function Open() return AuctionHouseFrame and AuctionHouseFrame:IsShown() end
	-- What goes on, for the windows that show the median (user, 2026-12-28: "how
	-- am I to know that anything is going on?"):
	-- "reading", share; "asking", seconds so far; "kept", when, and seconds to the
	-- next request while the auction house is open; "wait", seconds; "closed".
	function AuctionHouseAssistant_ScanState()
		if reading and not said then return "reading", done end
		local g = type(AuctionHouseAssistantGlobal) == "table" and AuctionHouseAssistantGlobal or {}
		local note = type(g.scanNote) == "table" and g.scanNote or {}
		local since = time() - (tonumber(g.lastReplicate) or 0)
		local n, all = Progress()
		if n and n < all and Open() then return "searching", n, all end
		if waiting and Open() then return "asking", since end
		local left = Open() and math.max(0, (note.answered and ASK_EVERY or ASK_AGAIN) - since) or nil
		local book = type(g.scan) == "table" and g.scan[House()]
		local at = type(book) == "table" and math.max(book.t or 0, book.s or 0) or 0
		if at > 0 then return "kept", at, left end
		if left then return "wait", left end
		return "closed"
	end

	-- One item at a time (user, 2026-12-28: the median without the wait for the
	-- whole auction house): the ones a window of ours shows, from its top down,
	-- each searched for as Sell does; the answer has all its auctions. The game
	-- takes 100 searches a minute. Only while that window is shown, and not
	-- while you sell, buy or cancel: those need the same line to the server.
	local QUERY_GAP, QUERY_WAIT = 0.65, 5 -- seconds; of one nobody sells there is often no answer
	local PAINT_EVERY = 3
	local MAX_PAGES = 20
	local wants = {} -- { ids, still }: the open recipe, then the list
	local flight -- the one asked for: { id, key, gear, t, pages }
	local failed, unknown = {}, nil
	local lastSent, lastPaint, changed = 0, 0, false
	local more = false -- painted while still searching: once more at the end
	local BUSY_FRAMES = { "AuctionatorSellingFrame", "AuctionatorCancellingFrame", "AuctionatorBuyItemFrame",
		"AuctionatorBuyCommodityFrame" }
	local function Busy()
		local AH = AuctionHouseFrame
		for _, frame in ipairs({ AH.ItemSellFrame or false, AH.CommoditiesSellFrame or false, AH.ItemBuyFrame or false,
			AH.CommoditiesBuyFrame or false }) do
			if frame and frame:IsVisible() then return true end
		end
		for _, name in ipairs(BUSY_FRAMES) do
			if _G[name] and _G[name]:IsVisible() then return true end
		end
	end
	local function BookNow()
		local g = AuctionHouseAssistantGlobal
		g.scan = type(g.scan) == "table" and g.scan or {}
		local book = g.scan[House()]
		if type(book) ~= "table" or type(book.items) ~= "table" then
			book = { items = {} }
			g.scan[House()] = book
		end
		book.at = type(book.at) == "table" and book.at or {} -- [id] = when searched for
		return book
	end
	-- Once an opening: a price that gets old meanwhile is not looked for again, the
	-- next answer of the whole house brings it (user, 2026-12-28: "why does the
	-- number go up and down?").
	local function Fresh(id)
		if settled[id] then return true end
		local book = BookNow()
		local now = time()
		-- not in the whole answer: nobody sells it (user, 2026-12-28: "257 / 386,
		-- where are the rest?": each of those was waited for, twice)
		if now - (book.at[id] or 0) < ASK_EVERY or book.t and now - book.t < ASK_EVERY
			and (FromBook(id) ~= nil or type(book.less) == "table" and not book.less[id]) then settled[id] = true end
		return settled[id]
	end
	local function Next()
		for try = 1, 2 do
			for i = 1, 2 do
				local w = wants[i]
				if w and w.still() then
					for _, id in ipairs(w.ids) do
						if not Fresh(id) and (failed[id] or 0) < try then return id end
					end
				end
			end
		end
	end
	function Progress()
		local w = wants[2]
		if not (w and w.still()) then return nil end
		local n = 0
		for _, id in ipairs(w.ids) do
			if Fresh(id) or failed[id] then n = n + 1 end
		end
		return n, #w.ids
	end
	local function Paint(all)
		changed, lastPaint, more = false, GetTime(), not all
		-- its columns are measured at the end only (user, 2026-12-30)
		if RecipeAssistant_PricesChanged then pcall(RecipeAssistant_PricesChanged, more) end
		if all and BagAssistant_Refresh then pcall(BagAssistant_Refresh) end
	end
	local function Failed(id)
		failed[id] = (failed[id] or 0) + 1
		if failed[id] >= 2 then settled[id] = true end
		flight, unknown = nil, nil
	end
	local function Send(id)
		local gear = IsGear(id)
		-- gear: level 0 is all of its levels and suffixes
		local key = gear and { itemID = id, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }
			or C_AuctionHouse.MakeItemKey(id)
		-- not known yet, the search would be dropped; asking for it loads it
		if not C_AuctionHouse.GetItemKeyInfo(key) then
			if not unknown or unknown.id ~= id then unknown = { id = id, t = GetTime() }
			elseif GetTime() - unknown.t > 3 then Failed(id) end
			return
		end
		unknown = nil
		lastSent = GetTime()
		flight = { id = id, key = key, gear = gear, t = lastSent, pages = 0 }
		local by = { { sortOrder = gear and 4 or 0, reverseSort = false } } -- by buyout; by price
		if gear then C_AuctionHouse.SendSellSearchQuery(key, by, true)
		else C_AuctionHouse.SendSearchQuery(key, by, true) end
	end
	-- how many rows of an item's auctions are here, and whether that is all
	local function Rows(id, key, commodity)
		if commodity then
			return C_AuctionHouse.GetNumCommoditySearchResults(id) or 0, C_AuctionHouse.HasFullCommoditySearchResults(id)
		end
		return C_AuctionHouse.GetNumItemSearchResults(key) or 0, C_AuctionHouse.HasFullItemSearchResults(key)
	end
	-- those rows: { [the book's key] = { [price] = how many } }, and whether they
	-- go from the cheapest up
	local function Sold(id, key, commodity, n)
		local sold, up, before = {}, true, 0
		for i = 1, n do
			local r, price, book
			if commodity then
				r = C_AuctionHouse.GetCommoditySearchResultInfo(id, i)
				price = r and r.unitPrice
			else
				r = C_AuctionHouse.GetItemSearchResultInfo(key, i)
				price = r and r.buyoutAmount
			end
			book = r and BookKey(id, r.itemLink)
			if book and price and price > 0 and (r.quantity or 0) > 0 then
				sold[book] = sold[book] or {}
				sold[book][price] = (sold[book][price] or 0) + r.quantity
				if price < before then up = false end
				before = price
			end
		end
		return sold, up
	end
	-- an answer, or a part of it, about the one asked for
	local function Take(commodity)
		local id, key = flight.id, flight.key
		local n, full = Rows(id, key, commodity)
		if n == 0 then return Failed(id) end -- said sometimes of one that is on sale: once more
		if not full then
			flight.pages, flight.t = flight.pages + 1, GetTime()
			-- a median of the cheapest ones alone would be wrong
			if flight.pages > MAX_PAGES then failed[id] = 1 return Failed(id) end
			if commodity then C_AuctionHouse.RequestMoreCommoditySearchResults(id)
			else C_AuctionHouse.RequestMoreItemSearchResults(key) end
			return
		end
		local sold = Sold(id, key, commodity, n)
		if not next(sold) then return Failed(id) end
		local book = BookNow()
		for name, at in pairs(sold) do book.items[name] = Entry(at) end
		book.at[id], book.s = time(), time()
		flight, changed = nil, true
		AuctionHouseAssistantGlobal.searched = (tonumber(AuctionHouseAssistantGlobal.searched) or 0) + 1
	end
	-- The item you have open to buy: its auctions are on the screen, and its prices
	-- are theirs at once (user, 2026-12-28: 56 silver in the tooltip beside a list
	-- from 23 on, the last request an hour old). The game sends the list in parts:
	-- the lowest is in the first one; for the median more is asked for, up to it.
	local open = { id = nil, pages = 0 }
	local function Shown(name)
		local f = AuctionHouseFrame and AuctionHouseFrame[name]
		return f and f:IsVisible()
	end
	local function Seen(id, key, commodity, anew)
		local ours = Shown(commodity and "CommoditiesBuyFrame" or "ItemBuyFrame")
		local other = _G[commodity and "AuctionatorBuyCommodityFrame" or "AuctionatorBuyItemFrame"]
		if not (ours or other and other:IsVisible()) then return end
		if anew or open.id ~= id then open.id, open.pages = id, 0 end
		local n, full = Rows(id, key, commodity)
		if n == 0 then return end
		local sold, up = Sold(id, key, commodity, n)
		local first = next(sold)
		if not first then return end
		-- a part of it sorted another way, or of several items, tells nothing yet
		if not full and (not up or next(sold, first)) then return end
		local total = not full and (commodity and C_AuctionHouse.GetCommoditySearchResultsQuantity(id)
			or not commodity and C_AuctionHouse.GetItemSearchResultsQuantity(key)) or nil
		if not full and not total then return end
		local book, news = BookNow(), false
		for name, at in pairs(sold) do
			local old = book.items[name]
			local entry, low, many = Entry(at, total)
			if entry then
				book.at[id] = time()
			else
				-- not down to the median yet: the one known stays till then
				local median, nMedian = (old or ""):match("^%d+:%d+:(%d+):(%d+)$")
				if median and tonumber(median) >= low then
					entry = ("%.0f:%.0f:%s:%s"):format(low, many, median, nMedian)
				end
				-- Auctionator's own frame asks for the rest itself
				if ours and open.pages < MAX_PAGES then
					open.pages = open.pages + 1
					if commodity then C_AuctionHouse.RequestMoreCommoditySearchResults(id)
					else C_AuctionHouse.RequestMoreItemSearchResults(key) end
				end
			end
			if entry and entry ~= old then book.items[name], news = entry, true end
		end
		if news then
			changed = true
			if BagAssistant_Refresh then pcall(BagAssistant_Refresh) end
		end
	end
	local function Step()
		local now = GetTime()
		if flight and now - flight.t > QUERY_WAIT then Failed(flight.id) end
		if changed and now - lastPaint >= PAINT_EVERY then Paint() end
		if flight or now - lastSent < QUERY_GAP or Busy() then return end
		local id = Next()
		if not id then
			if changed or more then Paint(true) end
			return
		end
		local ready = C_AuctionHouse.IsThrottledMessageSystemReady
		if ready and not ready() then return end
		Send(id)
	end
	-- ids: the items, the most wanted first; still(): is their window shown;
	-- first: before all others (the recipe that is open)
	function AuctionHouseAssistant_Search(ids, still, first)
		wants[first and 1 or 2] = { ids = ids, still = still }
	end
	do
		local opening = 0
		local s = CreateFrame("Frame")
		for _, event in ipairs({ "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "ITEM_SEARCH_RESULTS_UPDATED",
			"ITEM_SEARCH_RESULTS_ADDED", "COMMODITY_SEARCH_RESULTS_UPDATED", "COMMODITY_SEARCH_RESULTS_ADDED" }) do
			pcall(s.RegisterEvent, s, event)
		end
		s:SetScript("OnEvent", function(_, event, what)
			if event == "AUCTION_HOUSE_SHOW" then
				opening = opening + 1
				local mine = opening
				failed, flight, unknown, settled = {}, nil, nil, {}
				local function Tick()
					if mine ~= opening or not Open() then return end
					local ok, err = pcall(Step)
					if not ok then return Report("Searching for the prices", err) end
					C_Timer.After(0.2, Tick)
				end
				C_Timer.After(1, Tick)
			elseif event == "AUCTION_HOUSE_CLOSED" then
				opening, flight = opening + 1, nil
				if changed or more then Paint(true) end
			else
				local commodity = type(what) == "number"
				local id = commodity and what or type(what) == "table" and what.itemID
				if not id then return end
				if not flight or id ~= flight.id then
					local ok, err = pcall(Seen, id, what, commodity, event:find("UPDATED$") ~= nil)
					if not ok then Report("Reading the open item's prices", err) end
					return
				end
				local ok, err = pcall(Take, commodity)
				if not ok then
					settled[flight.id], flight = true, nil
					Report("Reading the prices", err)
				end
			end
		end)
	end

	-- Asks when it is time to: 15 minutes after the last one that was answered,
	-- three after one that was not. An answer still there and not kept is read
	-- without asking; not one that is only coming in: its event comes at its end.
	local function Ask()
		if reading or not Open() then return end
		if waiting then Note("there", C_AuctionHouse.GetNumReplicateItems()) end -- come in so far, no event yet
		local note = AuctionHouseAssistantGlobal.scanNote
		note = type(note) == "table" and note or {}
		if not waiting and note.ended ~= "kept" and C_AuctionHouse.GetNumReplicateItems() > had then
			again = 0
			return Read()
		end
		local last = tonumber(AuctionHouseAssistantGlobal.lastReplicate) or 0
		if time() - last < (note.answered and ASK_EVERY or ASK_AGAIN) then return end
		-- the game drops what is asked while it is busy with another request
		local ready = C_AuctionHouse.IsThrottledMessageSystemReady
		if ready and not ready() then return C_Timer.After(0.5, Ask) end
		local ok, err = pcall(C_AuctionHouse.ReplicateItems)
		if not ok then Report("Asking for the auction house's prices", err) end
	end

	local f = CreateFrame("Frame")
	local BUSY = "AUCTION_HOUSE_THROTTLED_MESSAGE_"
	for _, event in ipairs({ "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "REPLICATE_ITEM_LIST_UPDATE",
		BUSY .. "DROPPED", BUSY .. "QUEUED", BUSY .. "SENT", BUSY .. "RESPONSE_RECEIVED" }) do pcall(f.RegisterEvent, f, event) end
	local opening = 0
	f:SetScript("OnEvent", function(_, event)
		if event == "AUCTION_HOUSE_SHOW" then
			opening = opening + 1
			local mine = opening
			-- a little later, before Auctionator starts its own; then again and
			-- again while it is open, for when the 15 minutes are over
			local function Tick()
				if mine ~= opening or not Open() then return end
				Ask()
				C_Timer.After(30, Tick)
			end
			C_Timer.After(0.5, Tick)
		elseif event == "AUCTION_HOUSE_CLOSED" then
			opening = opening + 1
			if waiting or reading then Note("shut", time()) end
		elseif event ~= "REPLICATE_ITEM_LIST_UPDATE" then
			if waiting then
				local what, note = event:sub(#BUSY + 1):lower(), AuctionHouseAssistantGlobal.scanNote
				Note(what, (type(note) == "table" and note[what] or 0) + 1)
			end
		else
			local n = C_AuctionHouse.GetNumReplicateItems()
			if waiting then Note("told", n) end
			if not reading and n > (waiting and 0 or had) then
				-- or the same answer has grown since it was read
				waiting, again = false, 0
				Read()
			end
		end
	end)
end

-- The price of one, for the bags and item tooltips (user, 2026-12-21: "our
-- median minus one copper from the last scan"): the median of the item's
-- last look in Sell, less 1 copper; gear: of the ones exactly like it, else
-- of the ones with its main stat, else of the other variants. No look, or
-- nobody sold it then: nil. Second value: the lowest of that same look, less
-- 1 copper (the tooltip's first price; user, 2026-12-26), nil when unknown;
-- third: that lowest itself. Both of the last request of the whole house, or of
-- the item's own list opened since (to buy it, in Sell), when
-- the item is in it, and then the fourth and fifth: how many are on sale at the
-- lowest, and at the median (user, 2026-12-28).
local function LastMedian(h)
	local snap = type(h) == "table" and h[#h]
	if type(snap) ~= "table" then return nil end
	for _, i in ipairs({ 4, 10, 7 }) do -- group 3, the alike, before the others
		local m = snap[i]
		if type(m) == "number" and m > 0 then
			local low = snap[i - 1]
			return m, type(low) == "number" and low > 0 and low or nil
		end
	end
end

function AuctionHouseAssistant_Price(id, link)
	id = tonumber(id) or (link and tonumber(link:match("item:(%d+)")))
	if not id then return nil end
	local bLow, nLow, bMedian, nMedian = FromBook(id, link)
	if bLow then return math.max(1, bMedian - 1), math.max(1, bLow - 1), bLow, nLow, nMedian end
	local m, low = LastMedian(HistoryOf("c:" .. id))
	if not m then m, low = LastMedian(HistoryOf("i:" .. id)) end
	if not m and link then
		-- gear: by its name (with the suffix) and level, as Sell keys it
		local name = NameOf(link)
		local level = C_Item and C_Item.GetDetailedItemLevelInfo and C_Item.GetDetailedItemLevelInfo(link)
		if name then
			if level then m, low = LastMedian(HistoryOf(("g:%d:%s:%d"):format(id, name, level))) end
			if not m then
				-- the level read another way: the newest look of that name
				local prefix = ("g:%d:%s:"):format(id, name)
				local all = AuctionHouseAssistantGlobal and AuctionHouseAssistantGlobal.ahHistory
				local items = type(all) == "table" and all[House()]
				local newest = 0
				for key, h in pairs(type(items) == "table" and items or {}) do
					local snap = type(h) == "table" and h[#h]
					if key:sub(1, #prefix) == prefix and type(snap) == "table" and (snap[1] or 0) > newest then
						newest = snap[1]
						m, low = LastMedian(h)
					end
				end
			end
		end
	end
	if not m then return nil end
	return math.max(1, m - 1), low and math.max(1, low - 1) or nil, low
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
	t:SetColorTexture(unpack(ns.Look.DIM))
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
local LINE_H = 16 -- a heading (ns.Look.HEAD)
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

-- A thin line fading out at both ends.
local BRIGHT, CLEAR = { 0.12, 0.22, 0.25, 1 }, { 0.12, 0.22, 0.25, 0 }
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
		t:SetColorTexture(BRIGHT[1], BRIGHT[2], BRIGHT[3], 0.5)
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
	Fade(l, CLEAR, BRIGHT)
	Fade(r, BRIGHT, CLEAR)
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
	ns.Look.Big(c.head)
	c.head:SetJustifyH("LEFT")
	c.head:SetTextColor(unpack(ns.Look.GOLD))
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
	Shell(hist, Panel(), HIST_W, "Price history", "history") -- hides with the panel
	-- On the first group's heading line, at the right.
	hist.legend = hist:CreateFontString(nil, "OVERLAY", SMALL)
	hist.legend:SetText("|cff40ff40Min|r   |cffffd100Median|r   |cff999999Count|r")
	hist.charts = {}
	-- An X in its title bar, over the drag strip (Move.lua).
	local shell = hist.shell
	local x = CreateFrame("Button", nil, shell, "UIPanelCloseButton")
	x:SetSize(20, 20)
	x:SetPoint("TOPRIGHT", shell, "TOPRIGHT", -5, -4)
	x:SetFrameLevel(shell:GetFrameLevel() + 40)
	ns.Look.Close(x, 2)
	x:SetScript("OnClick", function()
		histClosed = true
		shell:Hide()
	end)
	-- Over the window and "Price put in" wherever it lies (user, 2026-12-20:
	-- dragged over them, their borders and radios showed through it): raised
	-- when it opens, and when clicked or dragged (toplevel).
	shell:SetToplevel(true)
	shell:HookScript("OnShow", function(self) self:Raise() end)
	-- Gone (its X, no history, another tab, the window shut): the window
	-- back where it was; a frame later, so going from one Sell frame to
	-- the other does not move it to and fro.
	shell:HookScript("OnHide", function()
		C_Timer.After(0, function()
			if shell:IsVisible() then return end
			homeTop = nil
			if ns.AHAuto then ns.AHAuto(nil) end
		end)
	end)
	-- Dragged loose: only until the window closes (Move.lua).
	AuctionHouseFrame:HookScript("OnHide", function() shell.loose = nil end)
	-- Bags opened or shut: room again.
	local function Again()
		C_Timer.After(0, function()
			if shell:IsVisible() then ArrangeHist() end
		end)
	end
	local bags = {}
	for i = 1, (NUM_CONTAINER_FRAMES or 13) do bags[#bags + 1] = _G["ContainerFrame" .. i] or false end
	-- and the boxes it hangs under, shown or not
	bags[#bags + 1] = _G.ContainerFrameCombinedBags or false
	bags[#bags + 1] = modeBox or false
	bags[#bags + 1] = markupBox or false
	for _, b in pairs(bags) do
		if b and b.HookScript then
			b:HookScript("OnShow", Again)
			b:HookScript("OnHide", Again)
		end
	end
	return hist
end

-- names: one heading per chart; idx: the group each chart shows in the
-- snapshots (default: in order). No history: hidden.
local function ShowHistory(key, names, idx)
	local h = key and HistoryOf(key)
	if histClosed or not (h and h[1] and names) then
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
	ArrangeHist()
end

-- The prices on the "Price put in" buttons (ModePrice's p; nil: none).
local function PutPrices(p)
	if modeBox and modeBox.SetPrices then modeBox.SetPrices(p or {}) end
end

-- "Your markup": rows { label, value }; a row without a value left out.
local function Markup(rows)
	if markupBox and markupBox.SetRows then markupBox.SetRows(rows) end
end

local function ItemLabel()
	if not sell.listDisplayedItemKey then mark.Set(sell) ShowPanel(sell) return end
	SafeBuild()
	local more = view.full and "" or "+"
	local price = sell.PriceInput:GetAmount()
	local e = {}
	local key, names, groups, idx
	local put, firstPut = {}, nil -- the prices to put in (ModePrice); those of the first group
	local markup -- rows of "Your markup"
	if view.gear then
		local eLow, eMedian, oLow, oMedian, eVs, oVs, ePut, oPut
		-- The first group: exactly like yours, or none is and these have its
		-- main stat (view.near, their heading).
		local near = view.near
		local hasE, hasO = #view.first > 0, #view.other > 0
		local firstP, firstOwn = near and alikeP or exactP, near and alikeOwn or exactOwn
		-- Only one of the two: that one alone, both panels half as tall.
		local both = hasE and hasO
		SetHalf(not both)
		-- Each group level with its chart, a line between (user,
		-- 2026-12-08); with no history yet, the same places.
		e.layout = Layout(both and 2 or 1)
		e[#e + 1] = { section = 1 }
		if hasE then
			eLow, eMedian, eVs, ePut = Group(e, near or "Exactly like yours", tostring(#view.first),
				firstP, firstOwn, MedianOf(firstP), price)
		elseif not hasO then
			e[#e + 1] = { head = "None exactly like yours" }
		end
		if hasO then
			if both then e[#e + 1] = { section = 2 } end
			oLow, oMedian, oVs, oPut = Group(e, "Other variants", #view.other .. more,
				otherP, otherOwn, MedianOf(otherP), price)
		end
		local t = Target()
		if t then
			-- The exact item: its name carries the suffix ("of Spirit").
			key = ("g:%d:%s:%d"):format(t.itemID or 0, t.name or "", t.level or 0)
			local first = { #view.first, eLow, eMedian }
			groups = { near and { 0 } or first, { #view.other, oLow, oMedian }, near and first or { 0 } }
			-- The prices of the first group, else of the other variants.
			put = eMedian and ePut or oPut or put
			firstPut = eMedian and ePut
			if both then
				markup = { { near and "Vs " .. near or "Vs exactly like yours", eVs }, { "Vs other variants", oVs } }
			else
				markup = { { "Vs lowest", eVs or oVs } }
			end
			if both then
				names, idx = { near or "Exactly like yours", "Other variants" }, { near and 3 or 1, 2 }
			elseif hasO then
				names, idx = { "Other variants" }, { 2 }
			else
				names, idx = { near or "Exactly like yours" }, { near and 3 or 1 }
			end
		end
	else
		SetHalf(true)
		local low, median, vs
		if allP[1] then
			low, median, vs, put = Group(e, "On sale", #allP .. more, allP, allOwn,
				MedianOf(allP), price)
		elseif view.full and view.n == 0 then
			e[1] = { head = "Nobody sells it now" }
		end
		key = "i:" .. sell.listDisplayedItemKey.itemID
		names = { "On sale" }
		groups = { { #allP, low, median } }
		markup = { { "Vs lowest", vs } }
	end
	if key and view.full then
		local at = {}
		for _, p in ipairs(view.gear and exactP or allP) do at[p] = (at[p] or 0) + 1 end
		local t = view.gear and Target()
		Look(sell.listDisplayedItemKey.itemID, t and t.link, at)
		Record(key, groups)
	end
	ShowPanel(sell, e)
	ShowHistory(key, names, idx)
	-- In the group the prices to put in are of.
	do
		local from, to = 1, list.getNumEntries and list.getNumEntries() or 0
		if view.on then
			if put == firstPut then to = #view.first else from = #view.first + 1 end
		end
		mark.Set(sell, mark.Find(price, from, to, function(i)
			local r = list.getEntry(i)
			return r and r.buyoutAmount
		end))
	end
	-- Last: putting the price in shows the panel again with it.
	PutPrices(put)
	Markup(markup)
	AutoPrice(sell, view.full, sell.listDisplayedItemKey.itemID, put)
end

-- Stacks: every item counts, so a stack of 12 weighs as 12 auctions of one.
local function CommodityLabel()
	local cList = cSell.GetCommoditiesSellList and cSell:GetCommoditiesSellList()
	local itemID = cList and cList.itemID
	if not itemID then mark.Set(cSell) ShowPanel(cSell) return end
	local rows, units = {}, 0
	local at, num = {}, C_AuctionHouse.GetNumCommoditySearchResults(itemID) -- each row's price
	for i = 1, num do
		local r = C_AuctionHouse.GetCommoditySearchResultInfo(itemID, i)
		at[i] = r and r.unitPrice
		if r and r.unitPrice and r.unitPrice > 0 and (r.quantity or 0) > 0 then
			rows[#rows + 1] = r
			units = units + r.quantity
		end
	end
	mark.Set(cSell, mark.Find(cSell.PriceInput:GetAmount(), 1, num, function(i) return at[i] end))
	local full = C_AuctionHouse.HasFullCommoditySearchResults(itemID)
	local key, names = "c:" .. itemID, { "On sale, price each" }
	SetHalf(true) -- one group: half as tall
	if units == 0 then
		if full then
			Look(itemID, nil, {})
			Record(key, { { 0 } })
		end
		PutPrices()
		Markup()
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
	local low, _, vs, put = Group(e, "On sale, price each", units .. (full and "" or "+"),
		prices, own, median, cSell.PriceInput:GetAmount())
	-- of stacks, the items, not the auctions
	put.at = {}
	for _, r in ipairs(rows) do put.at[r.unitPrice] = (put.at[r.unitPrice] or 0) + r.quantity end
	if full then
		Look(itemID, nil, put.at)
		Record(key, { { units, low, median } })
	end
	ShowPanel(cSell, e)
	ShowHistory(key, names)
	PutPrices(put)
	Markup({ { "Vs lowest", vs } })
	AutoPrice(cSell, full, itemID, put)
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
local function ModeBox()
	if modeBox then return modeBox end
	local shell = Panel().shell
	local box = ns.AHShell(shell, "Price put in")
	box:SetPoint("TOPLEFT", shell, "BOTTOMLEFT", 0, -SHELL_GAP)
	box:SetPoint("TOPRIGHT", shell, "BOTTOMRIGHT", 0, -SHELL_GAP)
	local inner = CreateFrame("Frame", nil, box)
	ns.AHInset(inner, box)
	box.radios = {}
	-- Each choice with its price on a button on the right (user, 2026-12-20:
	-- the "Put in" buttons in the panel said the same twice); a click puts
	-- that price in, as the panel's buttons did.
	-- A table, as those in item tooltips (user, 2026-12-30): the choice, how many
	-- there are at its price, the price.
	local LINE, HEAD, EDGE, CELL = BTN_H + 2, 20, 6, 6
	local FOOT = EDGE + HEAD + #MODES * LINE
	local function RowY(i) return -(EDGE + HEAD + (i - 0.5) * LINE) end
	local function Rule(layer, color)
		local tx = inner:CreateTexture(nil, layer)
		tx:SetColorTexture(unpack(color))
		return tx
	end
	local band = Rule("BACKGROUND", { 0.060, 0.125, 0.160, 1 })
	band:SetPoint("TOPLEFT", inner, "TOPLEFT", EDGE, -EDGE)
	band:SetPoint("TOPRIGHT", inner, "TOPRIGHT", -EDGE, -EDGE)
	band:SetHeight(HEAD)
	for i = -1, #MODES do   -- over and under the heads, under each choice
		local y = -(EDGE + (i < 0 and 0 or HEAD + i * LINE))
		local tx = Rule("BORDER", ns.Look.DIM)
		tx:SetHeight(1)
		tx:SetPoint("TOPLEFT", inner, "TOPLEFT", EDGE, y)
		tx:SetPoint("TOPRIGHT", inner, "TOPRIGHT", -EDGE, y)
	end
	local heads, downs = {}, {}
	for i, word in ipairs({ "Choice", "Available", "Price" }) do
		heads[i] = inner:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		heads[i]:SetText(word)
	end
	heads[1]:SetPoint("LEFT", inner, "TOPLEFT", EDGE + CELL, -EDGE - HEAD / 2)
	for i = 1, 4 do
		downs[i] = Rule("BORDER", ns.Look.DIM)
		downs[i]:SetWidth(1)
	end
	local function Down(tx, point, x)
		tx:ClearAllPoints()
		tx:SetPoint("TOP" .. point, inner, "TOP" .. point, x, -EDGE)
		tx:SetPoint("BOTTOM" .. point, inner, "TOP" .. point, x, -FOOT - 1)
	end
	Down(downs[1], "LEFT", EDGE)
	Down(downs[4], "RIGHT", -EDGE)
	-- wide: the buttons' width, count: the widest number's; from the right edge.
	local function Columns(wide, count)
		local price = EDGE + math.max(wide + 4, heads[3]:GetStringWidth() + 2 * CELL)
		local avail = price + math.ceil(math.max(count, heads[2]:GetStringWidth())) + 2 * CELL
		Down(downs[3], "RIGHT", -price)
		Down(downs[2], "RIGHT", -avail)
		for i, x in ipairs({ avail, price }) do
			heads[i + 1]:ClearAllPoints()
			heads[i + 1]:SetPoint("LEFT", inner, "TOPRIGHT", CELL - x, -EDGE - HEAD / 2)
		end
		for i, b in ipairs(box.prices) do
			b:SetWidth(wide)
			b.n:ClearAllPoints()
			b.n:SetPoint("LEFT", inner, "TOPRIGHT", CELL - avail, RowY(i))
			b.label:SetPoint("RIGHT", inner, "TOPRIGHT", -avail - 4, RowY(i))
		end
	end
	box.prices = {}
	for i, mode in ipairs(MODES) do
		local r = ns.AHRadio(inner, 14)
		r:SetPoint("LEFT", inner, "TOPLEFT", EDGE + CELL, RowY(i))
		local b = ns.Look.Button(inner, 60, BTN_H, "") -- as wide as its price: SetPrices
		b:SetPoint("RIGHT", inner, "TOPRIGHT", -EDGE - 2, RowY(i))
		b.coins = {}   -- one under another in all of them
		for _, kind in ipairs({ "c", "s", "g" }) do b.coins[kind] = b:CreateFontString(nil, "OVERLAY", NUM_FONT) end
		-- how many there are at just that price (user, 2026-12-30)
		b.n = inner:CreateFontString(nil, "OVERLAY", NUM_FONT)
		b:SetScript("OnClick", function(self)
			local owner = panel and panel.owner
			local ok, err = pcall(SetPrice, owner, self.price)
			if ok then ok, err = pcall(mark.Reveal, owner) end
			if not ok then Report("AuctionSell price", err) end
		end)
		b:Hide()
		box.prices[i] = b
		local t = inner:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		t:SetPoint("LEFT", r, "RIGHT", 4, 0)
		-- Short of its column's end (Columns): a long name cut there.
		b.label = t
		t:SetJustifyH("LEFT")
		t:SetWordWrap(false)
		t:SetText(mode[2])
		r.mode = mode[1]
		r:SetScript("OnClick", function(self)
			if type(AuctionHouseAssistantGlobal) ~= "table" then AuctionHouseAssistantGlobal = {} end
			AuctionHouseAssistantGlobal.ahPriceMode = self.mode
			for _, o in ipairs(box.radios) do o:SetChecked(o.mode == self.mode) end
			auto[sell] = nil
			if cSell then auto[cSell] = nil end
			if sell and sell:IsShown() then SafeItemLabel() end
			if cSell and cSell:IsShown() then SafeCommodityLabel() end
			-- AutoPrice waits for all the auctions, and with "1421+" it never came:
			-- the choice changed, the price did not (seen 2026-12-30). A click puts
			-- in what its button says.
			local owner, v = panel and panel.owner, box.prices[i].price
			local ok, err = pcall(function()
				if not (owner and owner:IsShown() and ItemIDOf(owner)) then return end
				if v and owner.PriceInput:GetAmount() ~= v then SetPrice(owner, v) end
				mark.Reveal(owner)
			end)
			if not ok then Report("AuctionSell price", err) end
		end)
		box.radios[i] = r
	end
	Columns(60, 0)
	box:SetHeight(ns.SHELL_T + ns.SHELL_B + FOOT + 1 + EDGE)
	-- The prices of the item in the Sell frame; none: no buttons. All as wide as
	-- the widest (user, 2026-12-30: 11 stood on a smaller one than 42).
	function box.SetPrices(p)
		local count, sums = 0, {}
		for i, mode in ipairs(MODES) do
			local b = box.prices[i]
			local v = ModePrice(mode[1], p)
			if v then
				local g, sv, cop = CoinParts(v)
				b.coins.g:SetText(g or "")
				b.coins.s:SetText(sv or "")
				b.coins.c:SetText(cop)
				sums[#sums + 1] = v
				local n = p.at and (p.at[v] or 0)
				b.n:SetText(n and (BreakUpLargeNumbers and BreakUpLargeNumbers(n) or n) or "")
				count = math.max(count, b.n:GetStringWidth())
				local c = n == 0 and 0.5 or 1   -- nobody there: grey
				b.n:SetTextColor(c, c, c)
				b.price = v
				b:Show()
			else
				b.n:SetText("")
				b.price = nil
				b:Hide()
			end
		end
		if not sums[1] then return end
		local w = COINS.Measure(sums)
		for _, b in ipairs(box.prices) do
			local x = -BTN_INSET - 2
			for _, kind in ipairs({ "c", "s", "g" }) do
				b.coins[kind]:ClearAllPoints()
				b.coins[kind]:SetPoint("RIGHT", b, "RIGHT", x, 0)
				if kind ~= "g" then x = x - w[kind] - COINS[kind] end
			end
		end
		Columns(w.all + 2 * BTN_INSET + 4, count)
	end
	box:SetScript("OnShow", function(self)
		local m = PriceMode()
		for _, o in ipairs(self.radios) do o:SetChecked(o.mode == m) end
	end)
	modeBox = box
	return box
end

-- "Your markup" (user, 2026-12-20): your price against the lowest, under
-- "Price put in", so a choice there shows what it makes of your price right
-- under it. One row, or one per group for gear in two. No price typed: hidden.
local function MarkupBox()
	if markupBox then return markupBox end
	local mb = ModeBox()
	local box = ns.AHShell(Panel().shell, "Your markup")
	box:SetPoint("TOPLEFT", mb, "BOTTOMLEFT", 0, -SHELL_GAP)
	box:SetPoint("TOPRIGHT", mb, "BOTTOMRIGHT", 0, -SHELL_GAP)
	local inner = CreateFrame("Frame", nil, box)
	ns.AHInset(inner, box)
	local LINE = 18
	box.rows = {}
	for i = 1, 2 do
		local l = inner:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		l:SetPoint("TOPLEFT", inner, "TOPLEFT", 8, -7 - (i - 1) * LINE)
		local v = inner:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		v:SetPoint("TOPRIGHT", inner, "TOPRIGHT", -8, -7 - (i - 1) * LINE)
		box.rows[i] = { l, v }
	end
	function box.SetRows(rows)
		local n = 0
		for _, r in ipairs(rows or {}) do
			if r[2] and n < #box.rows then
				n = n + 1
				box.rows[n][1]:SetText(r[1])
				box.rows[n][2]:SetText(r[2])
				box.rows[n][1]:Show()
				box.rows[n][2]:Show()
			end
		end
		for i = n + 1, #box.rows do
			box.rows[i][1]:Hide()
			box.rows[i][2]:Hide()
		end
		if n == 0 then box:Hide() return end
		box:SetHeight(ns.SHELL_T + ns.SHELL_B + 10 + n * LINE)
		box:Show()
	end
	box:Hide()
	markupBox = box
	return box
end

-- ------------------------------------------------------------ setup
local ev = CreateFrame("Frame")

-- No deposit from the game for a quantity of 0 (Max, with nothing to post just
-- then): its Sell frame counted on with nil, a Lua error (seen 2027-01-01).
-- Nothing instead; Create Auction stays grey, as for any empty quantity.
local function GuardDeposit(frame)
	local orig = frame.GetDepositAmount
	if not orig then return end
	frame.GetDepositAmount = function(...) return orig(...) or 0 end
end

local function Setup()
	-- The window dragged by its title bar (Move.lua), whatever the rest finds.
	if ns.MoveAH and AuctionHouseFrame then
		local ok, err = pcall(ns.MoveAH)
		if not ok then Report("Window dragging", err) end
	end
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
	GuardDeposit(sell)
	-- Not iterateExisting: that passes (frame, elementData) without the owner.
	-- Wrap's DirtyScrollFrame sets up every row again anyway.
	ScrollUtil.AddInitializedFrameCallback(list.ScrollBox, MarkRow, ev, false)
	mark.Watch(list)
	-- Another item put in: its price put in again (AutoPrice). Before the
	-- label's hook, so the label sees it.
	hooksecurefunc(sell, "SetItem", function() auto[sell] = nil end)
	do
		local ok, err = pcall(ModeBox)
		if not ok then Report("AuctionSell price choice", err) end
		ok, err = pcall(MarkupBox)
		if not ok then Report("AuctionSell markup", err) end
	end
	-- Price typed, quantity or duration changed, another item put in.
	hooksecurefunc(sell, "UpdatePostState", SafeItemLabel)
	hooksecurefunc(sell, "SetItem", SafeItemLabel)
	-- The panel goes with its Sell frame (another tab, the window closed).
	sell:HookScript("OnShow", SafeItemLabel)
	sell:HookScript("OnHide", function() ShowPanel(sell) end)
	-- Sell left (another tab, the window shut): the history's X forgotten.
	-- A frame later: going from one Sell frame to the other is not leaving.
	local function LeftSell()
		C_Timer.After(0, function()
			if not (sell:IsShown() or (cSell and cSell:IsShown())) then histClosed = false end
		end)
	end
	sell:HookScript("OnHide", LeftSell)
	ev:RegisterEvent("ITEM_SEARCH_RESULTS_UPDATED")
	ev:RegisterEvent("ITEM_SEARCH_RESULTS_ADDED")

	cSell = AuctionHouseFrame.CommoditiesSellFrame
	if cSell and cSell.PostButton and cSell.PriceInput then
		mark.Watch(mark.ListOf(cSell))
		GuardDeposit(cSell)
		hooksecurefunc(cSell, "SetItem", function() auto[cSell] = nil end)
		hooksecurefunc(cSell, "UpdatePostState", SafeCommodityLabel)
		hooksecurefunc(cSell, "SetItem", SafeCommodityLabel)
		cSell:HookScript("OnShow", SafeCommodityLabel)
		cSell:HookScript("OnHide", function() ShowPanel(cSell) end)
		cSell:HookScript("OnHide", LeftSell)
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

end)
