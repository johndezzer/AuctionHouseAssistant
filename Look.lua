-- The windows beside the auction house: "On sale now", "Price history", "Price
-- put in", "Your markup" (user, 2026-12-28: these too in the look of all our
-- windows, no longer the auction house's metal and rock). The colours, the
-- frame and the letters are the options' (Look in Options.lua).
local _, ns = ...
if ns.off then return end -- the old addon is on (Guard.lua)
-- Run once the saved settings are read, not at all while turned off (Guard.lua).
ns.Run(function()

-- What the frame and the title's bar take of a window, at each side of its content.
ns.SHELL_L, ns.SHELL_R, ns.SHELL_T, ns.SHELL_B = 5, 5, 26, 5
ns.SHELL_GAP = 2 -- between two windows, side by side or one under another

-- A window with its name in a bar on top, a thin line under it. Its content
-- goes in a frame of its own: ns.AHInset.
function ns.AHShell(parent, title)
	local Look = ns.Look
	local f = CreateFrame("Frame", nil, parent)
	local base = f:CreateTexture(nil, "BACKGROUND", nil, -8)
	base:SetAllPoints(f)
	Look.Paint(base, Look.GROUND, Look.GLASS)
	Look.Edge(f, 3, Look.RIM)
	Look.Edge(f, 0, Look.BRONZE)
	local line = f:CreateTexture(nil, "BORDER")
	Look.Paint(line, Look.LINE, 0.8)
	line:SetHeight(1)
	line:SetPoint("TOPLEFT", 4, 1 - ns.SHELL_T)
	line:SetPoint("TOPRIGHT", -4, 1 - ns.SHELL_T)
	f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	f.title:SetPoint("LEFT", f, "TOPLEFT", 12, -14)
	f.title:SetPoint("RIGHT", f, "TOPRIGHT", -28, -14)
	f.title:SetJustifyH("LEFT")
	f.title:SetWordWrap(false)
	f.title:SetTextColor(unpack(Look.GOLD))
	Look.Font(f.title)
	f.title:SetText(title or "")
	return f
end

-- Frame f inside shell, under its title.
function ns.AHInset(f, shell)
	f:SetPoint("TOPLEFT", shell, "TOPLEFT", ns.SHELL_L, -ns.SHELL_T)
	f:SetPoint("BOTTOMRIGHT", shell, "BOTTOMRIGHT", -ns.SHELL_R, ns.SHELL_B)
end

-- One of several choices: a round box, a gold dot in the chosen one.
function ns.AHRadio(parent, size)
	local Look = ns.Look
	local DISC = "Interface\\CharacterFrame\\TempPortraitAlphaMask"
	local r = CreateFrame("CheckButton", nil, parent)
	r:SetSize(size, size)
	for i, c in ipairs({ Look.BRONZE, Look.WELL }) do
		local t = r:CreateTexture(nil, "BACKGROUND", nil, i)
		t:SetTexture(DISC)
		t:SetVertexColor(unpack(c))
		t:SetPoint("CENTER")
		t:SetSize(size - 2 * (i - 1), size - 2 * (i - 1))
	end
	r:SetCheckedTexture(DISC)
	local dot = r:GetCheckedTexture()
	dot:SetVertexColor(unpack(Look.GOLD))
	dot:ClearAllPoints()
	dot:SetPoint("CENTER")
	dot:SetSize(size / 2, size / 2)
	r:SetHighlightTexture(DISC)
	r:GetHighlightTexture():SetVertexColor(Look.LIGHT[1], Look.LIGHT[2], Look.LIGHT[3], 0.25)
	return r
end

end)
