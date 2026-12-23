local _, ns = ...

--- The buttons under the raid board that change many slots at once. They only touch the
-- shamans this player may edit.

local BulkEdit = {}
ns.BulkEdit = BulkEdit

local L = ns.L
local Assignments, Group, Totems, Widgets = ns.Assignments, ns.Group, ns.Totems, ns.Widgets

local buttons = {}
local confirm

--- The edits that give `to` to every slot whose choice passes `matches`, for Group.EditAll.
local function Edits(matches, to)
	local group, edits = Group.Shown(), {}
	for _, shaman in ipairs(group.roster.shamans) do
		if Group.CanEdit(shaman.name) then
			for _, element in ipairs(Totems.ELEMENTS) do
				if matches(group.plan:Choice(shaman.name, element)) then
					edits[#edits + 1] = { name = shaman.name, element = element, key = to }
				end
			end
		end
	end
	return edits
end

local function UnsetAll()
	return Edits(function(choice) return choice ~= Assignments.CLEARED end, Assignments.CLEARED)
end

local function FillOwnChoice()
	return Edits(function(choice) return choice == Assignments.CLEARED end, Assignments.OWN_CHOICE)
end

local function ClearOwnChoice()
	return Edits(function(choice) return choice == Assignments.OWN_CHOICE end, Assignments.CLEARED)
end

--- `list` returns the edits the button would make. It's off when there are none.
local function NewButton(parent, width, text, tooltip, list, onClick)
	local button = Widgets.NewButton(parent, width, text, onClick or function()
		Group.EditAll(list())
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

--- Asks before unsetting everything.
local function CreateConfirm(parent)
	confirm = Widgets.NewPopup(parent, 340, 100, function()
		confirm:Hide()
		Group.EditAll(UnsetAll())
	end)
	confirm.title:SetText(L.UNSET_ALL)
	confirm.text = Widgets.NewText(confirm, "GameFontHighlightSmall", 14, -36, "")
end

local function ToggleConfirm()
	if confirm:IsShown() then
		confirm:Hide()
	else
		confirm.group = Group.Shown()
		confirm.text:SetText(L.UNSET_ALL_CONFIRM:format(#UnsetAll()))
		confirm:Show()
	end
end

--- Called whenever the board is redrawn.
function BulkEdit.Refresh()
	for _, button in ipairs(buttons) do
		button:SetEnabled(#button.list() > 0)
	end
	if confirm:IsShown() then
		local count = #UnsetAll()
		if count == 0 or confirm.group ~= Group.Shown() then
			confirm:Hide() -- nothing left to clear, or the example was opened or closed
		else
			confirm.text:SetText(L.UNSET_ALL_CONFIRM:format(count))
		end
	end
end

--- Returns the buttons { fillOwn, clearOwn, unsetAll }, for the board to place.
function BulkEdit.Create(parent)
	CreateConfirm(parent)
	return {
		fillOwn = NewButton(parent, 125, L.FILL_OWN, L.FILL_OWN_TIP, FillOwnChoice),
		clearOwn = NewButton(parent, 125, L.CLEAR_OWN, L.CLEAR_OWN_TIP, ClearOwnChoice),
		unsetAll = NewButton(parent, 90, L.UNSET_ALL, L.UNSET_ALL_TIP, UnsetAll, ToggleConfirm),
		confirm = confirm,
	}
end
