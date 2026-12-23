-- One look for this addon's windows and tables (user, 2026-12-08: "the
-- background you gave the auction house"): the look of the auction house's
-- own lists.
--  * The rock its frame has (PortraitFrameTemplate's background), darkened
--    to the colour under its lists, measured off a screenshot: they average
--    25 23 21, the plain rock 53 48 43.
--  * On an opaque base: nameplates behind showed through the rows.
--  * The game's inset border, its textures put on the frame itself
--    (NineSliceUtil), so they stay under the frame's own text and bands.
--    Without NineSliceUtil: a grey 1 px frame instead.
-- Textures only, no backdrop: a frame given this look gets no SetBackdrop.
local _, ns = ...
if ns.off then return end -- the old addon is on (Guard.lua)
-- Run once the saved settings are read, not at all while turned off (Guard.lua).
ns.Run(function()

local ROCK = "Interface\\FrameGeneral\\UI-Background-Rock"
local TINT = { 0.47, 0.48, 0.49 }

-- A grey 1 px frame: without NineSliceUtil.
local function Edges(f)
	local function Edge(a, b, w, h)
		local t = f:CreateTexture(nil, "BORDER")
		t:SetColorTexture(0.45, 0.45, 0.45, 0.9)
		t:SetPoint(a)
		t:SetPoint(b)
		if w then t:SetWidth(w) else t:SetHeight(h) end
	end
	Edge("TOPLEFT", "TOPRIGHT", nil, 1)
	Edge("BOTTOMLEFT", "BOTTOMRIGHT", nil, 1)
	Edge("TOPLEFT", "BOTTOMLEFT", 1, nil)
	Edge("TOPRIGHT", "BOTTOMRIGHT", 1, nil)
end

-- rockFile: the rock as the auction house has it, when known.
function ns.AHLook(f, rockFile)
	local base = f:CreateTexture(nil, "BACKGROUND", nil, -8)
	base:SetAllPoints()
	base:SetColorTexture(0, 0, 0, 1)
	local rock = f:CreateTexture(nil, "BACKGROUND", nil, -7)
	rock:SetPoint("TOPLEFT", 2, -2)
	rock:SetPoint("BOTTOMRIGHT", -2, 2)
	rock:SetTexture(rockFile or ROCK, "REPEAT", "REPEAT")
	rock:SetHorizTile(true)
	rock:SetVertTile(true)
	rock:SetVertexColor(TINT[1], TINT[2], TINT[3])
	f.ahLookBg = rock
	if NineSliceUtil and NineSliceUtil.ApplyLayoutByName then
		local ok = pcall(NineSliceUtil.ApplyLayoutByName, f, "InsetFrameTemplate")
		if ok then return end
	end
	Edges(f)
end

-- A window frame as the auction house's own (user, 2026-12-08: "headers and
-- frames like Blizzard's"): the game's metal border with its title bar
-- (DefaultPanelTemplate's ButtonFrameTemplateNoPortrait layout), the plain
-- rock inside, the title centred in the bar. Content goes in an inset:
-- ns.AHInset. Built by hand: only the layout and the atlases are shared.
ns.SHELL_L, ns.SHELL_R, ns.SHELL_T, ns.SHELL_B = 8, 4, 24, 5
function ns.AHShell(parent, title, rockFile)
	local f = CreateFrame("Frame", nil, parent)
	local bg = f:CreateTexture(nil, "BACKGROUND", nil, -6)
	bg:SetPoint("TOPLEFT", 6, -21)
	bg:SetPoint("BOTTOMRIGHT", -2, 2)
	bg:SetTexture(rockFile or ROCK, "REPEAT", "REPEAT")
	bg:SetHorizTile(true)
	bg:SetVertTile(true)
	local streaks = f:CreateTexture(nil, "BACKGROUND", nil, -5)
	if pcall(streaks.SetAtlas, streaks, "_UI-Frame-TopTileStreaks", true) then
		streaks:SetPoint("TOPLEFT", 6, -21)
		streaks:SetPoint("TOPRIGHT", -2, -21)
		streaks:SetHorizTile(true)
	end
	-- Above the content, as Blizzard's: the corners' metal overlaps it.
	local border = CreateFrame("Frame", nil, f)
	border:SetAllPoints()
	border:SetFrameLevel(f:GetFrameLevel() + 20)
	f.NineSlice = border
	local ok = NineSliceUtil and NineSliceUtil.ApplyLayoutByName
		and pcall(NineSliceUtil.ApplyLayoutByName, border, "ButtonFrameTemplateNoPortrait")
	if not ok then
		bg:SetPoint("TOPLEFT", 2, -2)
		Edges(border)
	end
	f.title = border:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	f.title:SetPoint("TOPLEFT", 30, -6)
	f.title:SetPoint("TOPRIGHT", -24, -6)
	f.title:SetWordWrap(false)
	f.title:SetText(title or "")
	return f
end

-- Frame f inside shell, where the game puts its lists.
function ns.AHInset(f, shell, rockFile)
	f:SetPoint("TOPLEFT", shell, "TOPLEFT", ns.SHELL_L, -ns.SHELL_T)
	f:SetPoint("BOTTOMRIGHT", shell, "BOTTOMRIGHT", -ns.SHELL_R, ns.SHELL_B)
	ns.AHLook(f, rockFile)
end

-- The quest windows (user, 2026-12-08, a try: "background and window bar as
-- Blizzard's, colour and picture"), taken from the game's own files, not
-- measured: the quest log's background picture (QuestMapFrame.xml,
-- QuestScrollFrame's "QuestLog-main-background"), and the metal window
-- frame with its title bar (ButtonFrameTemplateNoPortrait, as on the
-- auction house panels), both on the frame itself. The title bar is the
-- top ns.QUEST_BAR pixels: the window's title and buttons go there.
-- Without the picture: the darkened rock; without NineSliceUtil: grey edges.
ns.QUEST_BAR = 21
local QUEST_BG = "QuestLog-main-background"
-- The quest log's background picture on a texture; without the atlas, the
-- tinted rock. Also the bags' background (BagValue).
function ns.QuestBgTexture(bg)
	local has = C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(QUEST_BG)
	if not (has and pcall(bg.SetAtlas, bg, QUEST_BG, false)) then
		bg:SetTexture(ROCK, "REPEAT", "REPEAT")
		bg:SetHorizTile(true)
		bg:SetVertTile(true)
		bg:SetVertexColor(TINT[1], TINT[2], TINT[3])
	end
end

function ns.QuestLook(f)
	local base = f:CreateTexture(nil, "BACKGROUND", nil, -8)
	base:SetPoint("TOPLEFT", 4, -ns.QUEST_BAR)
	base:SetPoint("BOTTOMRIGHT", -2, 2)
	base:SetColorTexture(0, 0, 0, 1)
	local bg = f:CreateTexture(nil, "BACKGROUND", nil, -7)
	bg:SetPoint("TOPLEFT", 6, -ns.QUEST_BAR)
	bg:SetPoint("BOTTOMRIGHT", -2, 2)
	ns.QuestBgTexture(bg)
	f.questLookBg = bg
	local ok = NineSliceUtil and NineSliceUtil.ApplyLayoutByName
		and pcall(NineSliceUtil.ApplyLayoutByName, f, "ButtonFrameTemplateNoPortrait")
	if not ok then Edges(f) end
end

end)
