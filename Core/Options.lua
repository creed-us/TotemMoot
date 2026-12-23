local _, ns = ...

--- Display options, shared by all characters. One list feeds both the gear menu on the raid
-- board and the Totem Moot page in the game's options (Options > AddOns).
--
-- To add an option: give it a default in Core/Settings.lua, a place in Options.LIST, and a
-- label, OPTION_<name>, in Locales.

local L = ns.L

local Options = {}
ns.Options = Options

Options.LIST = { "groupByEffect", "hideUnlearned", "totemsByGroup", "shiftOwnChoice",
	"announceChanges", "minimapButton" }

local listeners = {} -- [option] = function(value)
local gameSettings = {} -- [option] = the game's object for the row on its options page

function Options.Get(option)
	return ns.Settings.account.options[option]
end

local function Store(option, value)
	ns.Settings.account.options[option] = value
	if listeners[option] then
		listeners[option](value)
	end
end

function Options.Set(option, value)
	Store(option, value)
	if gameSettings[option] then
		gameSettings[option]:NotifyUpdate() -- the options page may be open
	end
end

--- Calls `listener(value)` whenever the option is set, from either place.
function Options.OnChange(option, listener)
	listeners[option] = listener
end

local function OpenWindow()
	-- The client blocks addons from closing its panels in combat, and closing this one would
	-- drop changes that still wait for Apply. In those cases it simply stays open.
	if not InCombatLockdown() and not SettingsPanel:HasUnappliedSettings() then
		HideUIPanel(SettingsPanel)
	end
	ns.Window.Open()
end

--- Adds our page to the game's options. Call once, after the saved variables are loaded.
function Options.Register()
	local category, layout = Settings.RegisterVerticalLayoutCategory(L.WINDOW_TITLE)
	layout:AddInitializer(CreateSettingsButtonInitializer(
		L.OPTIONS_WINDOW, L.OPTIONS_WINDOW_BUTTON, OpenWindow, nil, true))

	for _, option in ipairs(Options.LIST) do
		local setting = Settings.RegisterProxySetting(category, "TOTEMMOOT_" .. option:upper(),
			Settings.VarType.Boolean, L["OPTION_" .. option], ns.Settings.DEFAULT_OPTIONS[option],
			function()
				return Options.Get(option)
			end,
			function(value)
				Store(option, value)
			end)
		Settings.CreateCheckbox(category, setting)
		gameSettings[option] = setting
	end
	Settings.RegisterAddOnCategory(category)
end
