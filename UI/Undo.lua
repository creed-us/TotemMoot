local _, ns = ...

--- The Undo and Redo buttons below the Moot Board. Undo reverses the player's last change, and Redo
-- makes it again. Right-clicking Undo lists the saved totem sets.

local Undo = {}
ns.Undo = Undo

local L = ns.L
local Group, History, Widgets = ns.Group, ns.History, ns.Widgets

local BUTTON_WIDTH = 70

local undo, redo

--- Returns an array of lines with the choices that restoring would bring back, one per shaman.
local function Describe(edits)
	local roster, lines, byName = Group.Shown().roster, {}, {}
	for _, edit in ipairs(edits) do
		local line = byName[edit.name]
		if not line then
			line = { name = ns.Roster.ShortName(roster, edit.name) }
			byName[edit.name] = line
			lines[#lines + 1] = line
		end
		line[#line + 1] = ns.Totems.byKey[edit.key] and Widgets.TotemName(edit.key) or Widgets.ChoiceName(edit.key)
	end
	for index, line in ipairs(lines) do
		lines[index] = L.NOTICE_CHANGE:format(line.name, table.concat(line, ", "))
	end
	return lines
end

--- Adds an entry to a menu for each saved set.
local function AddSaves(root)
	for _, save in ipairs(History.Saves()) do
		local edits = History.Changes(save)
		local title = save.kind == "closed" and L.RESTORE_CLOSED or save.name or L.RESTORE_ENCOUNTER
		local count = #edits == 0 and L.RESTORE_SAME
			or #edits == 1 and L.RESTORE_ONE
			or L.RESTORE_CHANGES:format(#edits)
		local entry = root:CreateButton(L.RESTORE_ENTRY:format(title, date("%H:%M", save.at), count), function()
			History.Restore(save)
		end)
		entry:SetEnabled(#edits > 0)
		if #edits > 0 then
			entry:SetTooltip(function(tooltip)
				GameTooltip_SetTitle(tooltip, title)
				for _, line in ipairs(Describe(edits)) do
					GameTooltip_AddNormalLine(tooltip, line)
				end
			end)
		end
	end
end

local function OpenMenu(owner)
	ns.Menus.Open(owner, function(root)
		root:CreateTitle(L.RESTORE)
		AddSaves(root)
	end)
end

--- Adds the saved sets to a menu as a submenu, if there are any.
function Undo.AddSubmenu(root)
	if #History.Saves() > 0 then
		AddSaves(root:CreateButton(L.RESTORE))
	end
end

--- Updates the buttons. Called each time the board is redrawn.
function Undo.Refresh()
	undo:SetEnabled(History.UndoLabel() ~= nil or #History.Saves() > 0)
	redo:SetEnabled(History.RedoLabel() ~= nil)
end

--- Updates the tooltip of a button that was just clicked. The mouse is still over it.
local function UpdateTooltip(button)
	button:GetScript("OnEnter")(button)
end

--- Creates the Undo and Redo buttons and returns them. The board positions them.
function Undo.Create(parent)
	undo = Widgets.NewButton(parent, BUTTON_WIDTH, L.UNDO, function(self, mouseButton)
		if mouseButton == "RightButton" or not History.Undo() then
			if #History.Saves() > 0 then
				OpenMenu(self)
			end
		else
			UpdateTooltip(self)
		end
	end)
	undo:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	undo:SetMotionScriptsWhileDisabled(true)
	Widgets.SetTooltip(undo, function()
		local label = History.UndoLabel()
		GameTooltip:SetText(L.UNDO, 1, 1, 1)
		GameTooltip:AddLine(label and L.UNDO_TIP:format(label) or L.UNDO_NOTHING, 1, 0.82, 0, true)
		if #History.Saves() > 0 then
			local other = ns.Gamepad.IsOn() and L.UNDO_GEAR or L.UNDO_RIGHT_CLICK
			GameTooltip:AddLine(label and other or L.UNDO_CLICK, 0.4, 0.9, 0.4, true)
		else
			GameTooltip:AddLine(L.UNDO_NO_SAVES, 0.8, 0.8, 0.8, true)
		end
	end)

	redo = Widgets.NewButton(parent, BUTTON_WIDTH, L.REDO, function(self)
		History.Redo()
		UpdateTooltip(self)
	end)
	redo:SetMotionScriptsWhileDisabled(true)
	Widgets.SetTooltip(redo, function()
		local label = History.RedoLabel()
		GameTooltip:SetText(L.REDO, 1, 1, 1)
		GameTooltip:AddLine(label and L.REDO_TIP:format(label) or L.REDO_NOTHING, 1, 0.82, 0, true)
	end)
	return undo, redo
end
