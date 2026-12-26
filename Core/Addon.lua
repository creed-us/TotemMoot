local ADDON_NAME, ns = ...

--- Startup, chat output and the /moot command.

local L = ns.L
local NAME = "|cff0070ddTotem Moot|r"

function ns.Print(message)
	DEFAULT_CHAT_FRAME:AddMessage(NAME .. ": " .. message)
end

--- True if this character has macros and Call spells to manage. Read once at load, because the
-- client can later hide unit details from addons.
ns.isShaman = select(2, UnitClass("player")) == "SHAMAN"

-------------------------------------------------------------------------------
-- Commands
-------------------------------------------------------------------------------

local function PrintStatus()
	ns.Print(L.STATUS_VERSION:format(C_AddOns.GetAddOnMetadata(ADDON_NAME, "Version") or "?"))
	if ns.Version.Newest() then
		ns.Print(L.UPDATE_AVAILABLE:format(ns.Version.Newest()))
	end

	if IsInRaid() then
		ns.Print(L.STATUS_GROUP_RAID)
	elseif IsInGroup() then
		ns.Print(L.STATUS_GROUP_SMALL)
	else
		ns.Print(L.STATUS_GROUP_SOLO)
	end

	ns.Print(ns.isShaman and L.STATUS_ROLE_SHAMAN or L.STATUS_ROLE_OTHER)
	if ns.isShaman and ns.Trust.IsPaused() then
		ns.Print(L.PAUSED)
	end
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

--- The TOC refers to this function by name (AddonCompartmentFunc).
function TotemMoot_OnAddonCompartmentClick()
	ns.Window.Toggle()
end

--- Called by the key binding in Bindings.xml. No key is assigned by default.
function TotemMoot_Toggle()
	ns.Window.Toggle()
end
BINDING_NAME_TOTEMMOOT_TOGGLE = L.BINDING_TOGGLE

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
	ns.Colors.Start()
	ns.MinimapButton.Start()
	ns.EncounterStrip.Start()
	ns.History.Start()
	ns.ReadyCheck.Start()
	ns.Chime.Start()
	if ns.isShaman then
		ns.Apply.Start()
	end
	if ns.Options.Get("startupMessage") then
		DEFAULT_CHAT_FRAME:AddMessage(L.LOADED:format(NAME))
	end
end
ns.Events.On("PLAYER_LOGIN", OnLogin)
