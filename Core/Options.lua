local _, ns = ...

--- Display options. Most are stored per account, and those in Settings.DEFAULT_CHARACTER_OPTIONS
-- per character. The Totem Moot page under Options > AddOns and the gear menus on the two tabs are
-- built from Options.SECTIONS.
--
-- To add an option, give it a default in Core/Settings.lua, add it to a section, and add its
-- label and tooltip to Locales as OPTION_<name> and TIP_OPTION_<name>. It becomes a checkbox
-- unless it is also listed in Options.CHOICES, Options.CHECKLISTS, Options.SLIDERS or
-- Options.ACTIONS.

local L = ns.L

local Options = {}
ns.Options = Options

--- Each section needs a heading in Locales, SECTION_<name>. The names of its options don't repeat what the
-- heading says. `tab` is the tab whose gear menu has the section, or nil if it is only on the options page, which
-- has all of them. If a section has a `parent`, its other options are grayed out while that one is off, and
-- indented below it on the page.
Options.SECTIONS = {
	{ name = "board", tab = "board", "groupByEffect", "hideUnlearned", "totemsByGroup", "shiftOwnChoice" },
	{ name = "encounters", tab = "board", "selectNext", "fillRecommended", "readyCheck" },
	{
		name = "assignments",
		tab = "macros",
		"announceChanges",
		"ignoreQueued",
		"paused",
		"followInRaid",
		"followInGroup",
		"trustedList",
	},
	{
		name = "chime",
		parent = "chime",
		"chime",
		"chimeSound",
		"chimeSoundID",
		"chimeVolume",
		"chimeChannel",
		"chimeTest",
	},
	{
		name = "window",
		tab = "board",
		"windowSize",
		"rememberPosition",
		"lockPosition",
		"openMacro",
	},
	{ name = "minimap", tab = "board", parent = "minimapButton", "minimapButton", "minimapTab" },
	{ name = "chat", tab = "board", "startupMessage" },
}

--- Options that aren't in a gear menu, because the tab itself has a control for them.
local ON_TAB = { paused = true, followInRaid = true, followInGroup = true }

--- [option] = the values to choose from. Each value needs a label in Locales, CHOICE_<value>.
Options.CHOICES = {
	chime = { "off", "ready", "broken", "both" },
	chimeChannel = { "Master", "SFX", "Music", "Ambience", "Dialog" }, -- the game's names
	-- Sound kit IDs, sorted by label. All of them are in SoundKitEntry of the Forever client. Blizzard's own
	-- lists, such as CooldownViewerSoundAlertData.lua, also have some that are only in the retail client.
	-- The player can also enter another ID.
	chimeSound = {
		5274,
		316773,
		316493,
		316712,
		316447,
		316733,
		278769,
		316736,
		316778,
		3175,
		316501,
		8959,
		316771,
		316779,
		3081,
	},
	minimapTab = { "last", "board", "macros" },
	readyCheck = { "off", "essentials", "all" },
}

--- [option] = the values that can be ticked, in any combination. The option's value is a table,
-- [value] = true or false. The menus add an entry at the end that ticks or clears all of them.
Options.CHECKLISTS = {
	followInRaid = { "leader", "assistants", "guild", "friends", "trusted" },
	followInGroup = { "leader", "guild", "friends", "trusted" }, -- only raids have assistants
}

--- [option] = the range of a slider, in percent.
Options.SLIDERS = {
	chimeVolume = { min = 5, max = 100, step = 5 },
	windowSize = { min = 70, max = 140, step = 5 },
}

--- Entries that do something and have no value: { buttonText, open() }. The text is for the
-- button on the options page.
Options.ACTIONS = {
	chimeSoundID = {
		buttonText = L.CHIME_ENTER,
		open = function()
			ns.Chime.AskForSound()
		end,
	},
	chimeTest = {
		buttonText = L.CHIME_PLAY,
		open = function()
			ns.Chime.Play()
		end,
	},
	openMacro = {
		buttonText = L.OPEN_MACRO_CREATE,
		open = function()
			ns.Print(L[ns.MacroWriter.CreateOpenMacro()])
		end,
	},
	trustedList = {
		buttonText = L.TRUSTED_EDIT,
		open = function()
			ns.TrustedList.Toggle()
		end,
	},
}
local EVERYONE = "everyone"

local SLIDER_WIDTH, SLIDER_HEIGHT = 200, 40 -- in a menu

local listeners = {} -- [option] = function(value)
local gameSettings = {} -- [option] = the game's setting object for that row of the options page
local pageID -- the game's number for the options page

local function Round(value)
	return math.floor(value + 0.5)
end

local function Saved(option)
	local isPerCharacter = ns.Settings.DEFAULT_CHARACTER_OPTIONS[option] ~= nil
	return (isPerCharacter and ns.Settings.character or ns.Settings.account).options
end

function Options.Get(option)
	return Saved(option)[option]
end

local function Store(option, value)
	Saved(option)[option] = value
	if listeners[option] then
		listeners[option](value)
	end
end

function Options.Set(option, value)
	Store(option, value)
	if gameSettings[option] then
		gameSettings[option]:NotifyUpdate() -- updates the options page if it is open
	end
end

--- True unless the option is off. `option` is a checkbox or has "off" as one of its choices.
local function IsOn(option)
	local value = Options.Get(option)
	return value ~= false and value ~= "off"
end

--- Calls `listener(value)` when the option is set, from a menu or the options page.
function Options.OnChange(option, listener)
	listeners[option] = listener
end

--- The label for one value of a choice option. Options are stored per account, so other classes
-- can also select the shaman tab; the label tells them it only applies to shamans.
function Options.ChoiceLabel(value)
	if value == "macros" and not ns.isShaman then
		return L.CHOICE_macros_other
	elseif type(value) == "number" and not tContains(Options.CHOICES.chimeSound, value) then
		return L.CHOICE_SOUND_ID:format(value)
	end
	return L["CHOICE_" .. value]
end

--- True if a value of a checklist is ticked. For EVERYONE, true if all of them are.
function Options.IsTicked(option, value)
	local ticked = Options.Get(option)
	if value ~= EVERYONE then
		return ticked[value]
	end
	for _, each in ipairs(Options.CHECKLISTS[option]) do
		if not ticked[each] then
			return false
		end
	end
	return true
end

--- True if everything in a checklist is ticked.
function Options.IsAllTicked(option)
	return Options.IsTicked(option, EVERYONE)
end

--- Returns the entries of a checklist as shown in the menus.
local function Entries(option)
	local entries = {}
	for index, value in ipairs(Options.CHECKLISTS[option]) do
		entries[index] = value
	end
	entries[#entries + 1] = EVERYONE
	return entries
end

--- Returns a new value for a checklist, with one entry switched.
local function Switched(option, entry)
	local ticked = {}
	for _, value in ipairs(Options.CHECKLISTS[option]) do
		if entry == EVERYONE then
			ticked[value] = not Options.IsAllTicked(option)
		else
			ticked[value] = Options.IsTicked(option, value) ~= (value == entry)
		end
	end
	return ticked
end

--- Returns a short text for the ticked entries of a checklist.
function Options.ChecklistText(option)
	if Options.IsAllTicked(option) then
		return Options.ChoiceLabel(EVERYONE)
	end
	local labels = {}
	for _, value in ipairs(Options.CHECKLISTS[option]) do
		if Options.IsTicked(option, value) then
			labels[#labels + 1] = Options.ChoiceLabel(value)
		end
	end
	return #labels > 0 and table.concat(labels, ", ") or L.CHECKLIST_NONE
end

-------------------------------------------------------------------------------
-- The gear menus
-------------------------------------------------------------------------------

local function AddTooltip(element, option)
	element:SetTooltip(function(tooltip)
		GameTooltip_SetTitle(tooltip, L["OPTION_" .. option])
		GameTooltip_AddNormalLine(tooltip, L["TIP_OPTION_" .. option])
	end)
end

--- Adds a radio button to a menu for each value of an option.
function Options.AddChoices(root, option)
	for _, value in ipairs(Options.CHOICES[option]) do
		AddTooltip(
			root:CreateRadio(Options.ChoiceLabel(value), function(choice)
				return Options.Get(option) == choice
			end, function(choice)
				Options.Set(option, choice)
			end, value),
			option
		)
	end
end

--- Adds a checkbox to a menu for each entry of a checklist.
function Options.AddChecklist(root, option)
	for _, entry in ipairs(Entries(option)) do
		AddTooltip(
			root:CreateCheckbox(Options.ChoiceLabel(entry), function()
				return Options.IsTicked(option, entry)
			end, function()
				Options.Set(option, Switched(option, entry))
			end),
			option
		)
	end
end

local function Percent(value)
	return L.PERCENT:format(value)
end

--- Adds the game's slider to a menu. Its label has the name of the option and the current value.
local function AddSlider(root, option)
	local range, Slider = Options.SLIDERS[option], MinimalSliderWithSteppersMixin
	local slider = root:CreateTemplate("MinimalSliderWithSteppersTemplate")
	slider:AddInitializer(function(frame)
		frame:SetEnabled(true)
		frame:Init(Options.Get(option), range.min, range.max, (range.max - range.min) / range.step, {
			[Slider.Label.Top] = function(value)
				return L.OPTION_VALUE:format(L["OPTION_" .. option], Percent(Round(value)))
			end,
		})
		frame:RegisterCallback(Slider.Event.OnValueChanged, function(_, value)
			Options.Set(option, Round(value))
		end, Options)
		return SLIDER_WIDTH, SLIDER_HEIGHT
	end)
	-- The game uses the frame again in other menus.
	slider:AddResetter(function(frame)
		frame:UnregisterCallback(Slider.Event.OnValueChanged, Options)
		frame:Release()
	end)
	return slider
end

--- Adds a submenu to a menu with every value of a slider, for controllers.
local function AddSliderValues(root, option)
	local range = Options.SLIDERS[option]
	local label = L.OPTION_VALUE:format(L["OPTION_" .. option], Percent(Options.Get(option)))
	local submenu = root:CreateButton(label)
	for step = range.min, range.max, range.step do
		submenu:CreateRadio(Percent(step), function(value)
			return Options.Get(option) == value
		end, function(value)
			Options.Set(option, value)
		end, step)
	end
	return submenu
end

--- Adds an option to a menu and returns the entry.
local function AddToMenu(root, option)
	local label, entry = L["OPTION_" .. option], nil
	if Options.SLIDERS[option] then
		return (ns.Gamepad.IsOn() and AddSliderValues or AddSlider)(root, option)
	elseif Options.CHOICES[option] then
		entry = root:CreateButton(label)
		Options.AddChoices(entry, option)
		return entry
	elseif Options.ACTIONS[option] then
		entry = root:CreateButton(label, Options.ACTIONS[option].open)
	else
		entry = root:CreateCheckbox(label, function()
			return Options.Get(option)
		end, function()
			Options.Set(option, not Options.Get(option))
		end)
	end
	AddTooltip(entry, option)
	return entry
end

local function AddSectionToMenu(root, section)
	root:CreateTitle(L["SECTION_" .. section.name])
	for _, option in ipairs(section) do
		if not ON_TAB[option] then
			local entry = AddToMenu(root, option)
			if section.parent and option ~= section.parent then
				entry:SetEnabled(function()
					return IsOn(section.parent)
				end)
			end
		end
	end
end

--- Opens the Totem Moot page in the game's options. The game doesn't allow this in combat.
function Options.Open()
	if not InCombatLockdown() then
		Settings.OpenToCategory(pageID)
	end
end

--- Adds an entry to a menu that opens the options page.
function Options.AddPageButton(root)
	local button = root:CreateButton(L.OPTIONS_PAGE, Options.Open)
	if InCombatLockdown() then
		button:SetEnabled(false)
		button:SetTooltip(function(tooltip)
			GameTooltip_SetTitle(tooltip, L.OPTIONS_COMBAT)
		end)
	end
end

--- Fills the gear menu of a tab with its sections and a link to the options page.
function Options.FillMenu(root, tab)
	-- With a mouse, the saved totem sets are opened by right-clicking Undo.
	if tab == "board" and ns.Gamepad.IsOn() then
		ns.Undo.AddSubmenu(root)
	end
	for _, section in ipairs(Options.SECTIONS) do
		if section.tab == tab then
			AddSectionToMenu(root, section)
			root:CreateDivider()
		end
	end
	Options.AddPageButton(root)
end

-------------------------------------------------------------------------------
-- The page in the game's options
-------------------------------------------------------------------------------

local function OpenWindow()
	-- Addons can't close the game's panels in combat, and closing the options page discards
	-- changes the player hasn't applied. In either case the page is left open.
	if not InCombatLockdown() and not SettingsPanel:HasUnappliedSettings() then
		HideUIPanel(SettingsPanel)
	end
	ns.Window.Open()
end

--- The game's checklist controls use a number in which each entry is one bit, in order.
local function IsBitSet(number, index)
	return math.floor(number / 2 ^ (index - 1)) % 2 == 1
end

local function ChecklistToNumber(option, ticked)
	local number, count = 0, 0
	local values = Options.CHECKLISTS[option]
	for index, value in ipairs(values) do
		if ticked[value] then
			number, count = number + 2 ^ (index - 1), count + 1
		end
	end
	return count == #values and number + 2 ^ #values or number -- the last bit is EVERYONE
end

local function NumberToChecklist(option, number)
	local values = Options.CHECKLISTS[option]
	local change = number - ChecklistToNumber(option, Options.Get(option))
	if math.abs(change) == 2 ^ #values then
		return Switched(option, EVERYONE) -- only that entry was clicked
	end
	local ticked = {}
	for index, value in ipairs(values) do
		ticked[value] = IsBitSet(number, index)
	end
	return ticked
end

local function Register(category, option, varType, default, get, set)
	local setting = Settings.RegisterProxySetting(
		category,
		"TOTEMMOOT_" .. option:upper(),
		varType,
		L["OPTION_" .. option],
		default,
		get,
		set
	)
	gameSettings[option] = setting
	return setting, L["TIP_OPTION_" .. option]
end

local function AddChecklistToPage(category, option)
	local default = ChecklistToNumber(option, ns.Settings.DEFAULT_CHARACTER_OPTIONS[option])
	local setting, tip = Register(category, option, Settings.VarType.Number, default, function()
		return ChecklistToNumber(option, Options.Get(option))
	end, function(number)
		Store(option, NumberToChecklist(option, number))
	end)
	local dropdown = Settings.CreateDropdown(category, setting, function()
		local container = Settings.CreateControlTextContainer()
		for index, entry in ipairs(Entries(option)) do
			container:AddCheckbox(index, Options.ChoiceLabel(entry))
		end
		return container:GetData()
	end, tip)
	dropdown.getSelectionTextFunc = function()
		return Options.ChecklistText(option)
	end
	return dropdown
end

--- Creates the game's slider for a setting in percent.
local function CreateSlider(category, setting, range, tip)
	local options = Settings.CreateSliderOptions(range.min, range.max, range.step)
	options:SetLabelFormatter(MinimalSliderWithSteppersMixin.Label.Right, Percent)
	return Settings.CreateSlider(category, setting, options, tip)
end

--- Creates the game's dropdown for an option with choices. If the player has entered a value that
-- isn't one of the choices, it is listed at the end.
local function CreateDropdown(category, setting, option, tip)
	return Settings.CreateDropdown(category, setting, function()
		local container = Settings.CreateControlTextContainer()
		for _, value in ipairs(Options.CHOICES[option]) do
			container:Add(value, Options.ChoiceLabel(value))
		end
		local current = Options.Get(option)
		if not tContains(Options.CHOICES[option], current) then
			container:Add(current, Options.ChoiceLabel(current))
		end
		return container:GetData()
	end, tip)
end

--- Adds a row to the options page and returns the game's object for it.
local function AddToPage(category, layout, option)
	local action, slider = Options.ACTIONS[option], Options.SLIDERS[option]
	if action then
		local row = CreateSettingsButtonInitializer(
			L["OPTION_" .. option],
			action.buttonText,
			action.open,
			L["TIP_OPTION_" .. option],
			true
		)
		layout:AddInitializer(row)
		return row
	elseif Options.CHECKLISTS[option] then
		return AddChecklistToPage(category, option)
	end
	local default = ns.Settings.DEFAULT_OPTIONS[option]
	if default == nil then
		default = ns.Settings.DEFAULT_CHARACTER_OPTIONS[option]
	end
	local setting, tip = Register(category, option, type(default), default, function()
		return Options.Get(option)
	end, function(value)
		Store(option, slider and Round(value) or value)
	end)
	if slider then
		return CreateSlider(category, setting, slider, tip)
	elseif Options.CHOICES[option] then
		return CreateDropdown(category, setting, option, tip)
	end
	return Settings.CreateCheckbox(category, setting, tip)
end

--- Adds the Totem Moot page to the game's options. Call once, after the saved variables have
-- loaded.
function Options.Register()
	local category, layout = Settings.RegisterVerticalLayoutCategory(L.WINDOW_TITLE)
	layout:AddInitializer(
		CreateSettingsButtonInitializer(L.OPTIONS_WINDOW, L.OPTIONS_WINDOW_BUTTON, OpenWindow, nil, true)
	)

	for _, section in ipairs(Options.SECTIONS) do
		layout:AddInitializer(CreateSettingsListSectionHeaderInitializer(L["SECTION_" .. section.name]))
		local parentRow
		for _, option in ipairs(section) do
			local row = AddToPage(category, layout, option)
			if option == section.parent then
				parentRow = row
			elseif parentRow then
				row:SetParentInitializer(parentRow, function()
					return IsOn(section.parent)
				end)
			end
		end
	end
	Settings.RegisterAddOnCategory(category)
	pageID = category:GetID()
end
