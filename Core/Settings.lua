local _, ns = ...

--- Saved variables: creation and defaults.
--
-- `account` is shared by every character. `character` holds personal choices such as totem
-- order. Other files read ns.Settings.account and ns.Settings.character, never the globals.

local Settings = {}
ns.Settings = Settings

--- Bump when the saved layout changes, and add the matching upgrade step then.
Settings.SCHEMA = 1

--- See Core/Options.lua.
Settings.DEFAULT_OPTIONS = {
	groupByEffect = true, -- in every totem menu: raid, group, then the rest
	hideUnlearned = false, -- leave out totems the shaman is known not to have
	totemsByGroup = true, -- recommended group-only totems go beside each raid group
	shiftOwnChoice = false, -- shift-click a slot on the raid board to set Own choice
	announceChanges = true, -- a line of chat when someone changes our totems
	minimapButton = false,
	minimapTab = "last", -- the tab it opens; see Options.CHOICES
}

local ACCOUNT_DEFAULTS = {
	schema = Settings.SCHEMA,
	options = Settings.DEFAULT_OPTIONS,
	-- encounter: the ID of the one picked on the raid board, if any
	minimapAngle = 200, -- degrees, counterclockwise from the right
}

-- Nothing here lets the addon change a macro or a Call: `manage` is empty and `call.page`
-- is 0 until the player turns something on.
local CHARACTER_DEFAULTS = {
	schema = Settings.SCHEMA,
	order = { "air", "earth", "water", "fire" },
	picks = {}, -- [element] = totem key; missing means no preference
	manage = {}, -- [macro kind] = true when the player opted in
	notInSequence = {}, -- [element] = true when left out of the sequence macro
	sequenceReset = "combat/15",
	macros = {}, -- [macro kind] = what we last wrote; see Output/MacroWriter.lua
	followGroup = true, -- group assignments come before `picks`, for whatever is opted into
	-- The group's plan, to survive /reload. `agreed` has the rows as others know them, for
	-- those where we have edits still to send. See Sync/Group.lua.
	group = { rows = {}, agreed = {}, savedAt = 0 },
	call = { page = 0, written = {}, previous = {} }, -- see Output/CallWriter.lua
}

--- Fills in whatever `saved` is missing, without touching values already there.
-- Tables are copied, so saved data never shares a table with the defaults.
function Settings.ApplyDefaults(saved, defaults)
	if type(saved) ~= "table" then
		saved = {}
	end
	for key, default in pairs(defaults) do
		if type(default) == "table" then
			saved[key] = Settings.ApplyDefaults(saved[key], default)
		elseif saved[key] == nil then
			saved[key] = default
		end
	end
	return saved
end

--- Call once the client has loaded our saved variables (ADDON_LOADED).
function Settings.Initialize()
	TotemMootDB = Settings.ApplyDefaults(TotemMootDB, ACCOUNT_DEFAULTS)
	TotemMootCharDB = Settings.ApplyDefaults(TotemMootCharDB, CHARACTER_DEFAULTS)

	Settings.account = TotemMootDB
	Settings.character = TotemMootCharDB
end
