local _, ns = ...

--- The buttons below the Moot Board that change many slots at once. Only shamans the player may
-- edit are affected. Locked slots are left alone.

local BulkEdit = {}
ns.BulkEdit = BulkEdit

local L = ns.L
local Assignments, Group, Totems, Widgets = ns.Assignments, ns.Group, ns.Totems, ns.Widgets

local buttons = {}

--- Returns the edits, for Group.EditAll, that set every slot whose choice passes `matches` to
-- `to`.
local function Edits(matches, to)
	local group, edits = Group.Shown(), {}
	for _, shaman in ipairs(group.roster.shamans) do
		for _, element in ipairs(Totems.ELEMENTS) do
			if Group.CanAssign(shaman.name, element) and matches(group.plan:Choice(shaman.name, element)) then
				edits[#edits + 1] = { name = shaman.name, element = element, key = to }
			end
		end
	end
	return edits
end

local function UnsetAll()
	return Edits(function(choice)
		return choice ~= Assignments.CLEARED
	end, Assignments.CLEARED)
end

local function FillOwnChoice()
	return Edits(function(choice)
		return choice == Assignments.CLEARED
	end, Assignments.OWN_CHOICE)
end

local function ClearOwnChoice()
	return Edits(function(choice)
		return choice == Assignments.OWN_CHOICE
	end, Assignments.CLEARED)
end

--- Creates a button. `list` returns the edits the button would make, and the button is disabled
-- when there are none.
local function NewButton(parent, width, text, tooltip, list)
	local button = Widgets.NewButton(parent, width, text, function()
		Group.EditAll(list(), text)
	end)
	button.list = list
	button:SetMotionScriptsWhileDisabled(true)
	Widgets.SetTooltip(button, function()
		GameTooltip:SetText(text, 1, 1, 1)
		GameTooltip:AddLine(tooltip, 1, 0.82, 0, true)
	end)
	buttons[#buttons + 1] = button
	return button
end

--- Updates the buttons. Called each time the board is redrawn.
function BulkEdit.Refresh()
	for _, button in ipairs(buttons) do
		button:SetEnabled(#button.list() > 0)
	end
end

--- Creates the buttons and returns them as { fillOwn, clearOwn, unsetAll }. The board positions
-- them.
function BulkEdit.Create(parent)
	return {
		fillOwn = NewButton(parent, 125, L.FILL_OWN, L.FILL_OWN_TIP, FillOwnChoice),
		clearOwn = NewButton(parent, 125, L.CLEAR_OWN, L.CLEAR_OWN_TIP, ClearOwnChoice),
		unsetAll = NewButton(parent, 90, L.UNSET_ALL, L.UNSET_ALL_TIP, UnsetAll),
	}
end
