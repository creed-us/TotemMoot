local _, ns = ...

--- Display options. Most are stored per account, and those in Settings.DEFAULT_CHARACTER_OPTIONS
-- per character. The gear menu on the raid board and the Totem Moot page under Options > AddOns
-- are both built from Options.SECTIONS.
--
-- To add an option, give it a default in Core/Settings.lua, add it to a section, and add its
-- label and tooltip to Locales as OPTION_<name> and TIP_OPTION_<name>. It becomes a checkbox
-- unless it is also listed in Options.CHOICES, Options.CHECKLISTS or Options.ACTIONS.

local L = ns.L

local Options = {}
ns.Options = Options

--- Each section needs a heading in Locales, SECTION_<name>.
Options.SECTIONS = {
	{ name = "board", "groupByEffect", "hideUnlearned", "totemsByGroup", "shiftOwnChoice" },
	{ name = "encounters", "selectHovered", "selectNext", "readyCheck" },
	{ name = "assignments", "announceChanges", "ignoreQueued", "followInRaid", "followInGroup", "trustedList" },
	{ name = "window", "rememberPosition", "minimapButton", "minimapTab" },
}

--- [option] = the values to choose from. Each value needs a label in Locales, CHOICE_<value>.
Options.CHOICES = {
	minimapTab = { "last", "board", "macros" },
	readyCheck = { "off", "essentials", "all" },
}

--- [option] = the values that can be ticked, in any combination. The option's value is a table,
-- [value] = true or false. The menus add an entry at the end that ticks or clears all of them.
Options.CHECKLISTS = {
	followInRaid = { "leader", "assistants", "guild", "friends", "trusted" },
	followInGroup = { "leader", "guild", "friends", "trusted" }, -- only raids have assistants
}

--- Entries that open something and have no value: { buttonText, open() }. The text is for the
-- button on the options page.
Options.ACTIONS = {
	trustedList = {
		buttonText = L.TRUSTED_EDIT,
		open = function()
			ns.TrustedList.Toggle()
		end,
	},
}
local EVERYONE = "everyone"

local listeners = {} -- [option] = function(value)
local gameSettings = {} -- [option] = the game's setting object for that row of the options page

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

--- Calls `listener(value)` when the option is set, from either menu.
function Options.OnChange(option, listener)
	listeners[option] = listener
end

--- The label for one value of a choice option. Options are stored per account, so other classes
-- can also select the shaman tab; the label tells them it only applies to shamans.
function Options.ChoiceLabel(value)
	if value == "macros" and not ns.isShaman then
		return L.CHOICE_macros_other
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
-- The gear menu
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
		AddTooltip(root:CreateRadio(Options.ChoiceLabel(value), function(choice)
			return Options.Get(option) == choice
		end, function(choice)
			Options.Set(option, choice)
		end, value), option)
	end
end

--- Adds a checkbox to a menu for each entry of a checklist.
function Options.AddChecklist(root, option)
	for _, entry in ipairs(Entries(option)) do
		AddTooltip(root:CreateCheckbox(Options.ChoiceLabel(entry), function()
			return Options.IsTicked(option, entry)
		end, function()
			Options.Set(option, Switched(option, entry))
		end), option)
	end
end

--- Adds an option to a menu, as a checkbox or as a submenu of values.
local function AddToMenu(root, option)
	local label = L["OPTION_" .. option]
	if Options.CHOICES[option] then
		Options.AddChoices(root:CreateButton(label), option)
	elseif Options.CHECKLISTS[option] then
		Options.AddChecklist(root:CreateButton(label), option)
	elseif Options.ACTIONS[option] then
		AddTooltip(root:CreateButton(label, Options.ACTIONS[option].open), option)
	else
		AddTooltip(root:CreateCheckbox(label, function()
			return Options.Get(option)
		end, function()
			Options.Set(option, not Options.Get(option))
		end), option)
	end
end

--- Adds all options to a menu, under the headings of their sections.
function Options.FillMenu(root)
	for _, section in ipairs(Options.SECTIONS) do
		root:CreateTitle(L["SECTION_" .. section.name])
		for _, option in ipairs(section) do
			AddToMenu(root, option)
		end
	end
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
	local setting = Settings.RegisterProxySetting(category, "TOTEMMOOT_" .. option:upper(), varType,
		L["OPTION_" .. option], default, get, set)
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
end

local function AddToPage(category, layout, option)
	local action = Options.ACTIONS[option]
	if action then
		layout:AddInitializer(CreateSettingsButtonInitializer(L["OPTION_" .. option], action.buttonText,
			action.open, L["TIP_OPTION_" .. option], true))
		return
	elseif Options.CHECKLISTS[option] then
		AddChecklistToPage(category, option)
		return
	end
	local choices = Options.CHOICES[option]
	local setting, tip = Register(category, option,
		choices and Settings.VarType.String or Settings.VarType.Boolean,
		ns.Settings.DEFAULT_OPTIONS[option], function()
			return Options.Get(option)
		end, function(value)
			Store(option, value)
		end)
	if choices then
		Settings.CreateDropdown(category, setting, function()
			local container = Settings.CreateControlTextContainer()
			for _, value in ipairs(choices) do
				container:Add(value, Options.ChoiceLabel(value))
			end
			return container:GetData()
		end, tip)
	else
		Settings.CreateCheckbox(category, setting, tip)
	end
end

--- Adds the Totem Moot page to the game's options. Call once, after the saved variables have
-- loaded.
function Options.Register()
	local category, layout = Settings.RegisterVerticalLayoutCategory(L.WINDOW_TITLE)
	layout:AddInitializer(CreateSettingsButtonInitializer(
		L.OPTIONS_WINDOW, L.OPTIONS_WINDOW_BUTTON, OpenWindow, nil, true))

	for _, section in ipairs(Options.SECTIONS) do
		layout:AddInitializer(CreateSettingsListSectionHeaderInitializer(L["SECTION_" .. section.name]))
		for _, option in ipairs(section) do
			AddToPage(category, layout, option)
		end
	end
	Settings.RegisterAddOnCategory(category)
end
