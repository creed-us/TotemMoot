local ADDON_NAME, ns = ...

--- Startup, chat output and the /moot command.

local L = ns.L
local PREFIX = "|cff0070ddTotem Moot|r: "

function ns.Print(message)
	DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. message)
end

--- True when this character's own macros and Call spells can be managed. Read once at load,
-- because the client can hide unit details from addons later on.
ns.isShaman = select(2, UnitClass("player")) == "SHAMAN"

-------------------------------------------------------------------------------
-- Commands
-------------------------------------------------------------------------------

local function PrintStatus()
	ns.Print(L.STATUS_VERSION:format(C_AddOns.GetAddOnMetadata(ADDON_NAME, "Version") or "?"))

	if IsInRaid() then
		ns.Print(L.STATUS_GROUP_RAID)
	elseif IsInGroup() then
		ns.Print(L.STATUS_GROUP_SMALL)
	else
		ns.Print(L.STATUS_GROUP_SOLO)
	end

	ns.Print(ns.isShaman and L.STATUS_ROLE_SHAMAN or L.STATUS_ROLE_OTHER)
end

-- [word] = handler(rest of the line)
local commands = {
	[""] = function()
		ns.Window.Toggle()
	end,
	status = PrintStatus,
	test = function()
		ns.Board.TogglePreview()
		if ns.Group.IsPreview() then
			ns.Window.ShowBoard()
		end
	end,
	help = function()
		ns.Print(L.COMMAND_HELP)
	end,
}

SLASH_TOTEMMOOT1 = "/moot"
SLASH_TOTEMMOOT2 = "/totemmoot"
SlashCmdList.TOTEMMOOT = function(input)
	local word, rest = input:match("^%s*(%S*)%s*(.-)%s*$")
	local command = commands[word:lower()]
	if command then
		command(rest)
	else
		ns.Print(L.COMMAND_UNKNOWN:format(word))
		ns.Print(L.COMMAND_HELP)
	end
end

--- Named in the TOC.
function TotemMoot_OnAddonCompartmentClick()
	ns.Window.Toggle()
end

-------------------------------------------------------------------------------
-- Startup
-------------------------------------------------------------------------------

local function OnAddonLoaded(_, loadedName)
	if loadedName ~= ADDON_NAME then
		return
	end
	ns.Events.Off("ADDON_LOADED", OnAddonLoaded)
	ns.Settings.Initialize()
	ns.Options.Register()
end

ns.Events.On("ADDON_LOADED", OnAddonLoaded)
ns.Group.Start()

local function OnLogin()
	ns.Events.Off("PLAYER_LOGIN", OnLogin)
	ns.MinimapButton.Start()
	if ns.isShaman then
		ns.Apply.Start()
	end
end
ns.Events.On("PLAYER_LOGIN", OnLogin)
