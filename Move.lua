-- Dragging (user, 2026-12-17: "drag all 3 together, or each on its own"):
--  * The auction house window, by its title bar: the panels beside it go
--    with it, as long as they hang on it.
--  * "On sale now" or "Price history", by its title bar: that one comes
--    loose and stays where it is put; "Price history" only until the window
--    closes (it is put in place by itself, AuctionSell.lua).
--  * Right click on a title bar: back to where it was. For the auction
--    house window, the game's own place the next time it is opened.
-- Places are kept for the account in AuctionHouseAssistantGlobal.ahPos, as
-- the top left corner on the screen.
local _, ns = ...
if ns.off then return end
-- Run once the saved settings are read, not at all while turned off (Guard.lua).
ns.Run(function()

local function Store()
	if type(AuctionHouseAssistantGlobal) ~= "table" then AuctionHouseAssistantGlobal = {} end
	local g = AuctionHouseAssistantGlobal
	if type(g.ahPos) ~= "table" then g.ahPos = {} end
	return g.ahPos
end

local function Saved(key)
	local p = Store()[key]
	if type(p) == "table" and tonumber(p[1]) and tonumber(p[2]) then return p end
end

local function Save(f, key)
	local l, t = f:GetLeft(), f:GetTop()
	if l and t then Store()[key] = { math.floor(l + 0.5), math.floor(t + 0.5) } end
end

local function Place(f, p)
	f:ClearAllPoints()
	f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", p[1], p[2])
end

-- A strip over a frame's title bar that takes the drag and the right click.
local function Handle(frame, left, right)
	local h = CreateFrame("Frame", nil, frame)
	h:SetPoint("TOPLEFT", frame, "TOPLEFT", left, 0)
	h:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -right, 0)
	h:SetHeight(22)
	h:SetFrameLevel(frame:GetFrameLevel() + 30) -- over what is in the frame
	h:EnableMouse(true)
	h:RegisterForDrag("LeftButton")
	return h
end

-- The auction house window. The game puts it in place each time it opens;
-- the place kept is put back right after.
function ns.MoveAH()
	local f = AuctionHouseFrame
	if not f or f.ahaMove then return end
	f.ahaMove = true
	f:SetMovable(true)
	f:SetClampedToScreen(true)
	-- Put in place for the price history (AuctionSell.lua, ns.AHAuto): kept
	-- over the game's place and the dragged one until the window closes or
	-- is dragged; home: its points before, put back when the history goes.
	local auto, home, dragged
	local function Locked() return InCombatLockdown() and f:IsProtected() end
	local function Apply()
		local p = auto or Saved("ah")
		if p and f:IsShown() and not Locked() then Place(f, p) end
	end
	-- left, top: its top left corner on the screen; nil: back where it was.
	-- False when it was dragged since it opened: then it stays put.
	function ns.AHAuto(left, top)
		if dragged then return false end
		if Locked() then return false end
		if left then
			if not home then
				home = {}
				for i = 1, f:GetNumPoints() do home[i] = { f:GetPoint(i) } end
			end
			auto = { left, top }
			Apply()
		elseif auto then
			auto = nil
			if home and home[1] then
				f:ClearAllPoints()
				for _, pt in ipairs(home) do f:SetPoint(unpack(pt)) end
			end
			home = nil
			Apply()
		end
		return true
	end
	f:HookScript("OnHide", function() auto, home, dragged = nil, nil, nil end)
	function ns.AHDragged() return dragged end
	-- Past its portrait, short of its close button.
	local h = Handle(f, 60, 28)
	h:SetScript("OnDragStart", function()
		if Locked() then return end
		auto, home, dragged = nil, nil, true
		f:StartMoving()
	end)
	h:SetScript("OnDragStop", function()
		f:StopMovingOrSizing()
		pcall(f.SetUserPlaced, f, false) -- ours to keep, not the game's layout file
		Save(f, "ah")
	end)
	h:SetScript("OnMouseUp", function(_, button)
		if button == "RightButton" then Store().ah = nil end
	end)
	f:HookScript("OnShow", function()
		Apply()
		C_Timer.After(0, Apply)
	end)
	if type(UpdateUIPanelPositions) == "function" then
		hooksecurefunc("UpdateUIPanelPositions", Apply)
	end
end

-- A panel's frame. attach(): puts it back beside its neighbour; height():
-- how tall it is when loose. forget: its place not kept (the price
-- history, user 2026-12-20: put in place by itself; dragged, it stays
-- only until the window closes), one kept before dropped.
function ns.MoveShell(shell, key, attach, height, forget)
	if forget then Store()[key] = nil end
	shell:SetMovable(true)
	shell:SetClampedToScreen(true)
	local h = Handle(shell, 0, 0)
	h:SetScript("OnDragStart", function()
		-- Hung between a top and a bottom it had no height of its own.
		shell:SetHeight(shell:GetHeight())
		shell:StartMoving()
	end)
	h:SetScript("OnDragStop", function()
		shell:StopMovingOrSizing()
		shell.loose = true
		if not forget then Save(shell, key) end
	end)
	h:SetScript("OnMouseUp", function(_, button)
		if button ~= "RightButton" or not shell.loose then return end
		Store()[key] = nil
		shell.loose = nil
		attach()
	end)
	local p = Saved(key)
	if p then
		shell.loose = true
		Place(shell, p)
		shell:SetHeight(height())
	end
end

end)
