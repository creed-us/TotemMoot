local _, ns = ...

--- Creates the saved variables and fills in defaults.
--
-- `account` applies to every character. `character` holds per-character choices such as totem
-- order. Other files use ns.Settings.account and ns.Settings.character instead of the globals.

local Settings = {}
ns.Settings = Settings

--- Increase this when the layout of the saved data changes, and add an upgrade step for the old
-- layout.
Settings.SCHEMA = 4

--- Core/Options.lua describes how options work.
Settings.DEFAULT_OPTIONS = {
	groupByEffect = true, -- divide totem menus into Raid, Group and Damage & Utility
	hideUnlearned = false, -- hide totems the shaman hasn't learned
	totemsByGroup = true, -- show group-only recommendations in each raid group's heading
	shiftOwnChoice = false, -- shift-click a slot on the Moot Board to set Own Choice
	announceChanges = true, -- print a chat message when someone changes this character's totems
	ignoreQueued = true, -- don't use assignments made in battlegrounds
	selectNext = false, -- select the next boss when the selected one dies
	fillRecommended = true, -- Auto Fill suggests all recommended totems; if off, only the basic ones
	-- "essentials" or "all" lists missing totems during a ready check; "essentials" is shown as Basic
	readyCheck = "off",
	chime = "off", -- when to play a sound about problems: "ready", "broken" or "both"; see UI/Chime.lua
	chimeSound = 316447, -- a sound kit ID
	chimeVolume = 50, -- percent
	chimeChannel = "Master",
	rememberPosition = false, -- open the window where it was last time
	lockPosition = false, -- the window can't be dragged
	windowSize = 100, -- percent
	minimapButton = false,
	minimapTab = "last", -- the tab the minimap button opens; see Options.CHOICES
	startupMessage = false, -- print a chat message at login
}

--- Options with a separate value for each character.
Settings.DEFAULT_CHARACTER_OPTIONS = {
	paused = false, -- true while the player uses only their own totems
	-- Whose assignments to use; see Core/Trust.lua.
	followInRaid = { leader = true, assistants = true, guild = false, friends = false, trusted = true },
	followInGroup = { leader = true, guild = false, friends = false, trusted = true },
}

local ACCOUNT_DEFAULTS = {
	schema = Settings.SCHEMA,
	options = Settings.DEFAULT_OPTIONS,
	trusted = { players = {}, guilds = {} }, -- [name in lowercase] = name; see Core/Trust.lua
	-- encounter: ID of the encounter selected on the Moot Board, or nil
	minimapAngle = 200, -- degrees, counterclockwise from the right
	-- windowPosition: { left, top } at a window size of 100%, saved only if "rememberPosition" or
	-- "lockPosition" is on
}

-- With these defaults the addon doesn't write any macro or Call: `manage` is empty and
-- `call.page` is 0.
local CHARACTER_DEFAULTS = {
	schema = Settings.SCHEMA,
	order = { "air", "earth", "water", "fire" },
	picks = {}, -- [element] = totem key, or nil for no preference
	locked = {}, -- [element] = true if nobody else may change that slot
	manage = {}, -- [macro kind] = true if the player has turned that macro on
	notInSequence = {}, -- [element] = true if left out of the sequence macro
	sequenceReset = "combat/15",
	macros = {}, -- [macro kind] = the last text written; see Output/MacroWriter.lua
	options = Settings.DEFAULT_CHARACTER_OPTIONS,
	-- The group's plan, saved so that it survives /reload. `agreed` holds the last rows the
	-- group is known to have, for shamans with edits that haven't been sent. See
	-- Sync/Group.lua. `replaced` holds this character's assignments that were replaced by
	-- someone they don't follow. `editors` and `guilds` hold what is known about other members;
	-- see Core/Trust.lua. `saves` holds the saved totem sets; see Sync/History.lua. `told` and
	-- `toldAt` hold what shamans without the addon were last whispered; see Sync/Whispers.lua.
	-- `covers` holds who covers a resistance instead of a shaman, and `agreedCovers` is to `covers` what
	-- `agreed` is to `rows`; see Sync/Covers.lua.
	group = {
		rows = {},
		agreed = {},
		replaced = {},
		editors = {},
		guilds = {},
		saves = {},
		savedAt = 0,
		told = {},
		toldAt = 0,
		covers = {},
		agreedCovers = {},
	},
	call = { page = 0, written = {}, previous = {} }, -- see Output/CallWriter.lua
}

--- Adds missing values to `saved` and leaves existing ones alone. Tables are copied, so that
-- saved data never shares a table with the defaults.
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

--- The sounds that 1.0.0-rc2 offered although the game doesn't have them.
local MISSING_SOUNDS = { 353387, 353392, 353405, 353423, 353426, 353428 }

--- Converts data saved by an older version.
local function Upgrade(saved)
	if type(saved) ~= "table" or saved.schema == Settings.SCHEMA then
		return
	end
	-- Up to 1.0.0-beta2, group assignments were either used or not, whoever made them.
	if saved.followGroup == false then
		saved.options = {
			followInRaid = { leader = false, assistants = false },
			followInGroup = { leader = false },
		}
	end
	saved.followGroup = nil
	-- Up to 1.0.0-rc1, this wasn't one of the options.
	if saved.paused ~= nil then
		saved.options = saved.options or {}
		saved.options.paused = saved.paused
		saved.paused = nil
	end
	if saved.options then
		saved.options.selectHovered = nil -- an option up to 1.0.0-rc2
		if tContains(MISSING_SOUNDS, saved.options.chimeSound) then
			saved.options.chimeSound = nil
		end
	end
	saved.schema = Settings.SCHEMA
end

--- Call once, on ADDON_LOADED.
function Settings.Initialize()
	Upgrade(TotemMootDB)
	Upgrade(TotemMootCharDB)
	TotemMootDB = Settings.ApplyDefaults(TotemMootDB, ACCOUNT_DEFAULTS)
	TotemMootCharDB = Settings.ApplyDefaults(TotemMootCharDB, CHARACTER_DEFAULTS)

	Settings.account = TotemMootDB
	Settings.character = TotemMootCharDB
end
