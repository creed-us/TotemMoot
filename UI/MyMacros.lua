local _, ns = ...

--- The My Macros tab. The shaman chooses preferred totems here, and turns on macros and a Call.

local MyMacros = { WIDTH = 596, HEIGHT = 524 }
ns.MyMacros = MyMacros

local L = ns.L
local Loadout, MacroWriter, CallWriter = ns.Loadout, ns.MacroWriter, ns.CallWriter
local Apply, Spells, Totems, Events = ns.Apply, ns.Spells, ns.Totems, ns.Events
local Widgets = ns.Widgets
local NewCheckbox, NewDropdown, NewText = Widgets.NewCheckbox, Widgets.NewDropdown, Widgets.NewText
local SetTooltip, EMPTY_ICON = Widgets.SetTooltip, Widgets.EMPTY_ICON

local Options = ns.Options

local WIDTH = MyMacros.WIDTH
local ROWS_TOP = -92
local ROW_HEIGHT = 46
local HEADER_OFFSET = 16 -- distance from a heading to the row it belongs to
local ELEMENT_ROW_SPACING = ROW_HEIGHT + 14 -- includes space for each row's heading
local OPTIONS_TOP = ROWS_TOP - 3 * ELEMENT_ROW_SPACING - ROW_HEIGHT - 10
local FOLLOW_SPACING = 32
local FOOTER_WIDTH = 330
local REPLACE_WIDTH = 340 -- the panel that asks before replacing a macro
local SEQUENCE_ICON = "Interface\\Icons\\Ability_Shaman_TotemRelocation" -- the Totemic Call icon
local COLUMN_TOTEM, COLUMN_SEQUENCE, COLUMN_LOCK, COLUMN_MACRO, COLUMN_FIX = 72, 312, 374, 436, 498
local MACRO_ICON_OFFSET, ICON_SIZE = 30, 26 -- the icon is to the right of its checkbox
-- The macro icons and the dropdowns below them end here. Only the buttons in COLUMN_FIX are further right.
local CONTENT_RIGHT = COLUMN_MACRO + MACRO_ICON_OFFSET + ICON_SIZE
local LABEL_RIGHT = 150 -- where the dropdowns for the Call and the checklists start

local RESETS = { "combat/15", "combat", "15", "target/combat/15" }

-- Status colors. The text has the same information.
local QUIET, GOOD, ATTENTION = { 0.6, 0.6, 0.6 }, { 0.4, 0.9, 0.4 }, { 1, 0.7, 0.2 }
local STATE_COLOR = {
	ok = GOOD,
	nopick = QUIET,
	create = QUIET,
	update = QUIET,
	pending = QUIET,
	assigned = QUIET,
}

local panel

-------------------------------------------------------------------------------
-- Small controls
-------------------------------------------------------------------------------

--- Runs a change to the player's settings and then applies it. Apply redraws the window.
local function Change(fn, ...)
	fn(...)
	Apply.Request()
end

--- Creates a status line with an optional button that fixes the problem shown.
local function NewStatus(parent, onFix)
	local status = { text = NewText(parent, "GameFontHighlightSmall", COLUMN_TOTEM + 4, -29, "") }
	status.text:SetWidth(COLUMN_FIX - COLUMN_TOTEM - 12)
	status.text:SetWordWrap(false)

	status.fix = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	status.fix:SetSize(72, 20)
	status.fix:SetPoint("TOPLEFT", COLUMN_FIX, -5) -- vertically centered on the row's checkboxes
	status.fix:SetScript("OnClick", onFix)

	function status:Set(state, text, fixLabel)
		self.text:SetText(text or "")
		self.text:SetTextColor(unpack(STATE_COLOR[state] or ATTENTION))
		self.fix:SetShown(fixLabel ~= nil)
		if fixLabel then
			self.fix:SetText(fixLabel)
		end
	end
	return status
end

-------------------------------------------------------------------------------
-- Macros
-------------------------------------------------------------------------------

StaticPopupDialogs.TOTEMMOOT_REPLACE_MACRO = {
	text = L.REPLACE_CONFIRM,
	button1 = YES,
	button2 = NO,
	OnAccept = function(_, kind)
		Change(MacroWriter.Overwrite, kind)
	end,
	timeout = 0,
	whileDead = true,
	hideOnEscape = true,
}

--- Asks in a panel of our own. With a controller, the game's popups have the same problem as its menus; see
-- UI/Menus.lua.
local function AskInPanel(kind)
	local popup = panel.replace
	if not popup then
		popup = Widgets.NewPopup(panel, REPLACE_WIDTH, REPLACE_WIDTH, function()
			panel.replace:Hide()
			Change(MacroWriter.Overwrite, panel.replace.kind)
		end)
		popup.start = popup.cancel -- so that pressing the button twice doesn't replace anything
		popup.title:SetWidth(REPLACE_WIDTH - 28)
		popup.title:SetJustifyH("LEFT")
		popup.title:SetFontObject("GameFontHighlight")
		panel.replace = popup
	end
	popup.kind = kind
	popup.title:SetText(L.REPLACE_CONFIRM:format(MacroWriter.NAMES[kind], MacroWriter.Body(kind)))
	popup:SetHeight(popup.title:GetStringHeight() + 60)
	popup:Show()
end

--- Creating a missing macro again needs no confirmation. Replacing the player's text does.
local function FixMacro(kind)
	if MacroWriter.State(kind) == "missing" then
		Change(MacroWriter.Overwrite, kind)
	elseif ns.Gamepad.IsOn() then
		AskInPanel(kind)
	else
		StaticPopup_Show("TOTEMMOOT_REPLACE_MACRO", MacroWriter.NAMES[kind], MacroWriter.Body(kind), kind)
	end
end

local function SetMacroManaged(kind, managed)
	if managed then
		Change(MacroWriter.OptIn, kind)
	else
		Change(Loadout.SetManaged, kind, false)
	end
end

--- Creates the macro's icon, which can be dragged to an action bar. `getKind` is a function
-- because a row can change to another element.
local function NewMacroButton(parent, x, y, getKind)
	local button = CreateFrame("Button", nil, parent)
	button:SetSize(ICON_SIZE, ICON_SIZE)
	button:SetPoint("TOPLEFT", x, y)
	button.icon = button:CreateTexture(nil, "ARTWORK")
	button.icon:SetAllPoints()
	button:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
	button:RegisterForDrag("LeftButton")

	local function PickUp()
		local index = MacroWriter.Index(getKind())
		if index and not InCombatLockdown() then
			PickupMacro(index)
		end
	end
	button:SetScript("OnDragStart", PickUp)
	button:SetScript("OnClick", function()
		if not ns.Gamepad.IsOn() then -- a controller can't place what the cursor holds
			PickUp()
		end
	end)

	SetTooltip(button, function()
		GameTooltip:SetText(MacroWriter.NAMES[getKind()], 1, 1, 1)
		GameTooltip:AddLine(MacroWriter.Body(getKind()), 0.8, 0.8, 0.8, true)
		local tip = ns.Gamepad.IsOn() and L.TIP_PICKUP_GAMEPAD
			or InCombatLockdown() and L.TIP_PICKUP_COMBAT
			or L.TIP_PICKUP
		GameTooltip:AddLine(tip, nil, nil, nil, true)
	end)
	return button
end

--- Returns the name of the first totem in the sequence that has a cooldown, or nil.
local function SequenceBlocker()
	for _, key in ipairs(Loadout.SequenceKeys()) do
		if Spells.HasCooldown(key) then
			return Spells.Name(key)
		end
	end
end

--- Updates the icon, checkbox and status for one macro.
local function RefreshMacro(kind, checkbox, button, status, icon)
	local state = MacroWriter.State(kind)
	checkbox:SetChecked(state ~= "off")
	button:SetShown(state ~= "off" and MacroWriter.Index(kind) ~= nil)
	button.icon:SetTexture(icon or EMPTY_ICON)

	local blocker = kind == "sequence" and state == "ok" and SequenceBlocker()
	if state == "off" or state == "ok" and not blocker then
		status:Set("ok", nil)
		return
	end
	-- Show the reason next to the control the player just clicked.
	local waiting = (state == "create" or state == "update") and Apply.WaitingFor()
	if waiting then
		status:Set("waiting", L["WAITING_" .. waiting])
		return
	end
	if blocker then
		status:Set("cooldown", L.SEQUENCE_COOLDOWN:format(blocker))
	else
		local fixable = state == "missing" or state == "edited" or state == "nametaken"
		status:Set(state, L["STATE_" .. state], fixable and L["FIX_" .. state] or nil)
	end
end

-------------------------------------------------------------------------------
-- Element rows
-------------------------------------------------------------------------------

local function BuildTotemMenu(row, root)
	local element = row.element
	local function IsSelected(key)
		return (Loadout.Pick(element) or false) == key
	end
	local function Select(key)
		ns.Group.SetMyPick(element, key or nil)
	end

	root:CreateRadio(L.NO_PREFERENCE, IsSelected, Select, false)
	Widgets.AddTotems(root, element, function(totem)
		-- Keep a selected totem in the list even if a talent change has made it unavailable.
		return Spells.IsKnown(totem.key) or Loadout.Pick(element) == totem.key
	end, function(totem)
		root:CreateRadio(Widgets.TotemLabel(totem.key), IsSelected, Select, totem.key)
	end)
end

--- True if a totem is assigned that isn't the player's preference, or that their macros don't use.
local function IsDifferent(element)
	local assigned, pick = ns.Group.MyAssignment(element), Loadout.Pick(element)
	local current = Loadout.Current(element)
	return assigned ~= nil and current ~= nil and (assigned ~= current or pick ~= nil and assigned ~= pick)
end

--- Creates the icon beside the dropdown that explains the difference; see IsDifferent.
local function NewDifferenceTip(row)
	local tip = CreateFrame("Frame", nil, row)
	tip:SetSize(16, 16)
	tip:SetPoint("TOPLEFT", COLUMN_TOTEM + 207, -7)
	tip:EnableMouse(true)
	local icon = tip:CreateTexture(nil, "ARTWORK")
	icon:SetAllPoints()
	icon:SetTexture("Interface\\FriendsFrame\\InformationIcon")
	SetTooltip(tip, function()
		if IsDifferent(row.element) then -- it may have changed since then
			local key, by = ns.Group.MyAssignment(row.element)
			GameTooltip:SetText(L.ASSIGNED:format(by, Spells.DisplayName(key)), 1, 1, 1, 1, true)
			local follows, reason = ns.Trust.Follows(by)
			local text = follows and L.TIP_DIFFERS or L["IGNORING_" .. reason] .. " " .. L.TIP_DIFFERS_IGNORED
			local other = follows and Loadout.Pick(row.element) or Loadout.Current(row.element)
			GameTooltip:AddLine(text:format(Spells.DisplayName(other)), nil, nil, nil, true)
		end
	end)
	ns.Gamepad.StopAt(tip)
	return tip
end

local function NewArrow(row, direction, y, step, tip)
	local arrow = CreateFrame("Button", nil, row)
	arrow:SetSize(16, 16)
	arrow:SetPoint("TOPLEFT", 50, y)
	local texture = "Interface\\Buttons\\UI-ScrollBar-Scroll" .. direction .. "Button-"
	arrow:SetNormalTexture(texture .. "Up")
	arrow:SetPushedTexture(texture .. "Down")
	arrow:SetDisabledTexture(texture .. "Disabled")
	arrow:SetHighlightTexture(texture .. "Highlight", "ADD")
	for _, region in ipairs({
		arrow:GetNormalTexture(),
		arrow:GetPushedTexture(),
		arrow:GetDisabledTexture(),
		arrow:GetHighlightTexture(),
	}) do
		region:SetTexCoord(0.25, 0.75, 0.25, 0.75)
	end
	arrow:SetScript("OnClick", function()
		Change(Loadout.Move, row.position, row.position + step)
	end)
	SetTooltip(arrow, function()
		GameTooltip:SetText(tip, 1, 1, 1)
		GameTooltip:AddLine(L.TIP_ORDER_USE, nil, nil, nil, true)
	end)
	return arrow
end

local function NewElementRow(parent, position)
	local row = CreateFrame("Frame", nil, parent)
	row:SetSize(WIDTH - 24, ROW_HEIGHT)
	row:SetPoint("TOPLEFT", 12, ROWS_TOP - (position - 1) * ELEMENT_ROW_SPACING)
	row.position = position
	row.element = Loadout.Order()[position] -- set first, because creating the dropdown builds its menu

	row.header = NewText(row, "GameFontNormalSmall", 10, HEADER_OFFSET, "")
	row.icon = row:CreateTexture(nil, "ARTWORK")
	row.icon:SetSize(34, 34)
	row.icon:SetPoint("TOPLEFT", 10, -3)

	row.up = NewArrow(row, "Up", -4, -1, L.TIP_MOVE_UP)
	row.down = NewArrow(row, "Down", -20, 1, L.TIP_MOVE_DOWN)

	row.dropdown = NewDropdown(row, COLUMN_TOTEM, -2, 205, function(root)
		BuildTotemMenu(row, root)
	end)
	row.difference = NewDifferenceTip(row)

	row.inSequence = NewCheckbox(row, COLUMN_SEQUENCE, -2, function(checked)
		Change(Loadout.SetInSequence, row.element, checked)
	end)
	SetTooltip(row.inSequence, function()
		GameTooltip:SetText(L.TIP_IN_SEQUENCE:format(L[row.element]))
	end)

	row.locked = NewCheckbox(row, COLUMN_LOCK, -2, function(checked)
		ns.Group.SetMyLock(row.element, checked)
	end)
	SetTooltip(row.locked, function()
		GameTooltip:SetText(L.TIP_LOCK_TITLE:format(L[row.element]), 1, 1, 1)
		GameTooltip:AddLine(L.TIP_LOCK, nil, nil, nil, true)
	end)

	row.manage = NewCheckbox(row, COLUMN_MACRO, -2, function(checked)
		SetMacroManaged(row.element, checked)
	end)
	SetTooltip(row.manage, function()
		GameTooltip:SetText(L.TIP_MANAGE_TITLE:format(MacroWriter.NAMES[row.element]), 1, 1, 1)
		GameTooltip:AddLine(L.TIP_MANAGE_ELEMENT:format(L[row.element]), nil, nil, nil, true)
		GameTooltip:AddLine(L.TIP_MANAGE_OFF, 0.8, 0.8, 0.8, true)
	end)
	row.macro = NewMacroButton(row, COLUMN_MACRO + MACRO_ICON_OFFSET, -2, function()
		return row.element
	end)

	row.status = NewStatus(row, function()
		FixMacro(row.element)
	end)
	return row
end

local function RefreshElementRow(row)
	row.element = Loadout.Order()[row.position]
	local key, assignedBy = Loadout.Current(row.element)
	local icon = key and Spells.Icon(key)

	row.header:SetText(L[row.element])
	row.icon:SetTexture(icon or EMPTY_ICON)
	row.icon:SetDesaturated(key == nil)
	row.up:SetEnabled(row.position > 1)
	row.down:SetEnabled(row.position < #panel.rows)
	row.dropdown:GenerateMenu()
	row.difference:SetShown(IsDifferent(row.element))
	row.inSequence:SetChecked(Loadout.IsInSequence(row.element))
	row.locked:SetChecked(Loadout.IsLocked(row.element))
	RefreshMacro(row.element, row.manage, row.macro, row.status, icon)

	-- The group's assignment is in use and not the totem in the dropdown, so say so. A status
	-- that needs the player's attention is shown instead of this.
	local state = MacroWriter.State(row.element)
	if assignedBy and (state == "off" or state == "ok") then
		row.status:Set(state == "ok" and "ok" or "assigned", L.ASSIGNED:format(assignedBy, Spells.DisplayName(key)))
	end
end

-------------------------------------------------------------------------------
-- Sequence and Call rows
-------------------------------------------------------------------------------

local function NewOptionRow(parent, position)
	local row = CreateFrame("Frame", nil, parent)
	row:SetSize(WIDTH - 24, ROW_HEIGHT)
	row:SetPoint("TOPLEFT", 12, OPTIONS_TOP - (position - 1) * ROW_HEIGHT)
	return row
end

local function NewSequenceRow(parent)
	local row = NewOptionRow(parent, 1)
	row.manage = NewCheckbox(row, 10, -2, function(checked)
		SetMacroManaged("sequence", checked)
	end)
	SetTooltip(row.manage, function()
		GameTooltip:SetText(L.TIP_MANAGE_TITLE:format(MacroWriter.NAMES.sequence), 1, 1, 1)
		GameTooltip:AddLine(L.TIP_MANAGE_SEQUENCE, nil, nil, nil, true)
		GameTooltip:AddLine(L.TIP_MANAGE_OFF, 0.8, 0.8, 0.8, true)
	end)
	NewText(row, "GameFontNormal", 40, -9, L.SEQUENCE_LABEL)
	row.macro = NewMacroButton(row, 150, -2, function()
		return "sequence"
	end)

	NewText(row, "GameFontHighlightSmall", 190, -10, L.SEQUENCE_RESET)
	row.reset = NewDropdown(row, 260, -2, CONTENT_RIGHT - 260, function(root)
		for _, reset in ipairs(RESETS) do
			root:CreateRadio(L[reset], function(value)
				return Loadout.SequenceReset() == value
			end, function(value)
				Change(Loadout.SetSequenceReset, value)
			end, reset)
		end
	end)

	row.status = NewStatus(row, function()
		FixMacro("sequence")
	end)
	return row
end

local function NewCallRow(parent)
	local row = NewOptionRow(parent, 2)
	NewText(row, "GameFontNormal", 14, -9, L.CALL_LABEL)
	row.page = NewDropdown(row, LABEL_RIGHT, -2, CONTENT_RIGHT - LABEL_RIGHT, function(root)
		local function IsSelected(page)
			return Loadout.CallPage() == page
		end
		local function Select(page)
			Change(Loadout.SetCallPage, page)
		end
		root:CreateRadio(L.CALL_NONE, IsSelected, Select, 0)
		for page, spell in ipairs(CallWriter.SPELLS) do
			if CallWriter.IsKnown(page) then
				root:CreateRadio(C_Spell.GetSpellName(spell), IsSelected, Select, page)
			end
		end
	end)
	row.status = NewStatus(row, function()
		Change(CallWriter.Reapply)
	end)
	return row
end

--- Creates a dropdown for one of the checklists of whom to follow. The same checklists are in the
-- options. Setting one updates the macros; see Sync/Group.lua.
local function NewFollowDropdown(row, option, y)
	NewText(row, "GameFontNormal", 14, y - 7, L["OPTION_" .. option])
	local dropdown = NewDropdown(row, LABEL_RIGHT, y, CONTENT_RIGHT - LABEL_RIGHT, function(root)
		Options.AddChecklist(root, option)
	end)
	dropdown:SetSelectionText(function()
		return Options.ChecklistText(option)
	end)
	dropdown:SetTooltip(function(tooltip)
		GameTooltip_SetTitle(tooltip, L["OPTION_" .. option])
		GameTooltip_AddNormalLine(tooltip, L["TIP_OPTION_" .. option])
	end)
	return dropdown
end

local function NewFollowRow(parent)
	local row = NewOptionRow(parent, 3)
	row.inRaid = NewFollowDropdown(row, "followInRaid", -2)
	row.inGroup = NewFollowDropdown(row, "followInGroup", -2 - FOLLOW_SPACING)
	return row
end

-- The Call has four slots and one status line. Show the state that matters most.
local CALL_PRIORITY = { "pending", "changed", "notallowed", "unknown", "ok", "nopick" }

local function RefreshCallRow(row)
	row.page:GenerateMenu()

	local found = {}
	for _, element in ipairs(Loadout.Order()) do
		local state = CallWriter.State(element)
		found[state] = found[state] or L[element]
	end
	if found.off then
		row.status:Set("ok", nil)
		return
	end
	for _, state in ipairs(CALL_PRIORITY) do
		if found[state] then
			local text = state ~= "ok" and L["CALL_STATE_" .. state]:format(found[state]) or nil
			row.status:Set(state, text, state == "changed" and L.FIX_changed or nil)
			return
		end
	end
end

-------------------------------------------------------------------------------
-- Panel
-------------------------------------------------------------------------------

local function Refresh()
	for _, row in ipairs(panel.rows) do
		RefreshElementRow(row)
	end
	RefreshMacro("sequence", panel.sequence.manage, panel.sequence.macro, panel.sequence.status, SEQUENCE_ICON)
	RefreshCallRow(panel.call)
	panel.follow.inRaid:GenerateMenu()
	panel.follow.inGroup:GenerateMenu()
	panel.pause:SetText(Widgets.PauseLabel())

	local waiting = Apply.WaitingFor()
	if waiting then
		panel.footer:SetText(L["WAITING_" .. waiting])
	elseif ns.Trust.IsPaused() then
		panel.footer:SetText(L.PAUSED_USES_OWN)
	elseif Loadout.CallPage() > 0 and C_AddOns.IsAddOnLoaded("ShamanPower") then
		panel.footer:SetText(L.CALL_SHAMANPOWER)
	else
		panel.footer:SetText("")
	end
	ns.Gamepad.Update()
end

--- Returns the lines of buttons for the D-pad; see UI/Gamepad.lua.
local function GetLines()
	local lines = { { panel.options } }
	for _, row in ipairs(panel.rows) do
		lines[#lines + 1] = {
			row.up,
			row.dropdown,
			row.difference,
			row.inSequence,
			row.locked,
			row.manage,
			row.macro,
			row.status.fix,
		}
		lines[#lines + 1] = { row.down, sameColumnOnly = true, right = row.dropdown } -- below the other arrow
	end
	local sequence, call, follow = panel.sequence, panel.call, panel.follow
	lines[#lines + 1] = { sequence.manage, sequence.macro, sequence.reset, sequence.status.fix }
	lines[#lines + 1] = { call.page, call.status.fix }
	lines[#lines + 1] = { follow.inRaid }
	lines[#lines + 1] = { follow.inGroup }
	lines[#lines + 1] = { panel.pause }
	return lines
end

-- Changing the action bar page fires one event per slot. Redraw once for all of them.
local refreshScheduled = false

local function RefreshSoon()
	if refreshScheduled then
		return
	end
	refreshScheduled = true
	C_Timer.After(0, function()
		refreshScheduled = false
		if panel:IsVisible() then
			Refresh()
		end
	end)
end

-- A macro slot may have become free, or a managed macro may have been edited.
local function OnMacrosChanged()
	Apply.RequestSoon()
end

local function StartWatching()
	Events.On("UPDATE_MACROS", OnMacrosChanged)
	Events.On("ACTIONBAR_SLOT_CHANGED", RefreshSoon)
	Apply.Request()
end

local function StopWatching()
	Events.Off("UPDATE_MACROS", OnMacrosChanged)
	Events.Off("ACTIONBAR_SLOT_CHANGED", RefreshSoon)
end

function MyMacros.Create(window)
	panel = CreateFrame("Frame", nil, window)
	panel:Hide()
	panel.Refresh, panel.GetLines = Refresh, GetLines

	local intro = NewText(panel, "GameFontHighlightSmall", 70, -32, L.INTRO)
	intro:SetWidth(WIDTH - 112)
	panel.options = Widgets.NewGearButton(panel, "macros")

	local headerY = ROWS_TOP + HEADER_OFFSET
	NewText(panel, "GameFontNormalSmall", 12 + COLUMN_TOTEM + 4, headerY, L.HEADER_TOTEM)
	for column, label in pairs({
		[COLUMN_SEQUENCE] = L.HEADER_SEQUENCE,
		[COLUMN_LOCK] = L.HEADER_LOCKED,
		[COLUMN_MACRO] = L.HEADER_MACRO,
	}) do
		local header = NewText(panel, "GameFontNormalSmall", 0, 0, label)
		header:ClearAllPoints()
		header:SetPoint("TOP", panel, "TOPLEFT", 12 + column + 13, headerY) -- centered on the checkboxes
	end

	panel.rows = {}
	for position = 1, #Totems.ELEMENTS do
		panel.rows[position] = NewElementRow(panel, position)
	end
	panel.start = panel.rows[1].dropdown
	panel.sequence = NewSequenceRow(panel)
	panel.call = NewCallRow(panel)
	panel.follow = NewFollowRow(panel)
	panel.pause = Widgets.NewButton(panel, 160, "", function(self)
		Widgets.TogglePause()
		self:GetScript("OnEnter")(self) -- the mouse is still over the button, so update its tooltip
	end)
	panel.pause:SetPoint("BOTTOMRIGHT", -14, 12)
	SetTooltip(panel.pause, function()
		GameTooltip:SetText(Widgets.PauseLabel())
		GameTooltip:AddLine(ns.Trust.IsPaused() and L.TIP_RESUME or L.TIP_PAUSE, nil, nil, nil, true)
	end)
	panel.footer = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
	panel.footer:SetPoint("BOTTOMLEFT", 26, 14)
	panel.footer:SetWidth(FOOTER_WIDTH)
	panel.footer:SetJustifyH("LEFT")

	-- These handlers also run when the whole window is shown or hidden.
	panel:SetScript("OnShow", StartWatching)
	panel:SetScript("OnHide", StopWatching)
	return panel
end
