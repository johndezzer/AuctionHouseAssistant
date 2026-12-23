-- Loaded first. This addon was a part of John Dezzer's Adventurer Assistant.
-- While that one is on too, this one stays off (ns.off: every file stops at
-- its top), since both would change the same frames, and takes that one's
-- settings into its own: once per character, and once for the account-wide
-- ones. Then the old one is turned off and this one starts with them.
local ADDON, ns = ...
local OLD = "JohnDezzerAdventurerAssistant"
local TITLE = "Auction House Assistant"
local DB_NAME, GLOBAL_NAME = "AuctionHouseAssistantDB", "AuctionHouseAssistantGlobal"
-- The old addon's settings that are this one's ("all": every one but SKIP).
local DB_KEYS = { "marketMinimap" }
local GLOBAL_KEYS = { "ahHistory", "ahPriceMode" }
local SKIP = {  }

local IsLoaded = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
ns.off = IsLoaded and IsLoaded(OLD) and true or false

-- Turned off in its options (user, 2026-12-24: "a switch by the name that
-- turns the whole addon off", with a reload): the files hand their code to
-- ns.Run, run in their order on this addon's load, when the saved settings
-- are there. Off: none of it runs, only the options page (Options.lua).
local parts = {}
function ns.Run(fn) parts[#parts + 1] = fn end
local function RunParts()
	local list = parts
	parts = {}
	if ns.off or ns.TurnedOff() then return end
	-- Each on its own; an error goes to the game's handler, as a file's would.
	for _, fn in ipairs(list) do xpcall(fn, geterrorhandler()) end
end
function ns.TurnedOff()
	return type(_G[DB_NAME]) == "table" and _G[DB_NAME].disabled == true
end
function ns.SetTurnedOff(off)
	_G[DB_NAME].disabled = off and true or nil
	if C_UI and C_UI.Reload then C_UI.Reload() else ReloadUI() end
end

local function Copy(v)
	if type(v) ~= "table" then return v end
	local t = {}
	for k, x in pairs(v) do t[k] = Copy(x) end
	return t
end

local function Take(from, to, keys)
	if type(from) ~= "table" then return end
	if keys == "all" then
		for k, v in pairs(from) do
			if to[k] == nil and not SKIP[k] then to[k] = Copy(v) end
		end
		return
	end
	for _, k in ipairs(keys) do
		if to[k] == nil and from[k] ~= nil then to[k] = Copy(from[k]) end
	end
end

local f = CreateFrame("Frame")
f:RegisterEvent("ADDON_LOADED")
f:RegisterEvent("PLAYER_LOGIN")
f:SetScript("OnEvent", function(self, event, name)
	if event == "ADDON_LOADED" then
		if name ~= ADDON then return end
		self:UnregisterEvent("ADDON_LOADED")
		if type(_G[DB_NAME]) ~= "table" then _G[DB_NAME] = {} end
		if type(_G[GLOBAL_NAME]) ~= "table" then _G[GLOBAL_NAME] = {} end
		local db, g = _G[DB_NAME], _G[GLOBAL_NAME]
		if not ns.off then RunParts() return end
		if not db.fromOld then
			Take(_G.QuestKillXPDB, db, DB_KEYS)
			db.fromOld = true
		end
		if not g.fromOld then
			Take(_G.QuestKillXPGlobal, g, GLOBAL_KEYS)
			g.fromOld = true
		end
		return
	end
	self:UnregisterEvent("PLAYER_LOGIN")
	if ns.off and DEFAULT_CHAT_FRAME then
		DEFAULT_CHAT_FRAME:AddMessage("|cffffd200" .. TITLE .. ":|r off while John Dezzer's Adventurer Assistant"
			.. " is on. Your settings are copied: turn the old addon off in the AddOns list, then /reload.")
	end
end)
