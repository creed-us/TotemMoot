local _, ns = ...

--- The Moot Board tab. Shows each shaman's assignments, who made them, and any warnings.

local Board = { WIDTH = 700, HEIGHT = 524 }
ns.Board = Board

local L = ns.L
local Assignments = ns.Assignments
local Conflicts, EncounterStrip, Group = ns.Conflicts, ns.EncounterStrip, ns.Group
local Options, Roster = ns.Options, ns.Roster
local Spells, Totems, Transport, Widgets = ns.Spells, ns.Totems, ns.Transport, ns.Widgets

local STRIP_TOP, LIST_TOP, LIST_BOTTOM = -60, -108, 74
local ROW_HEIGHT, GROUP_HEIGHT = 30, 28
local GROUP_GAP = 12 -- space between raid groups; the divider is drawn in the middle
local NAME_WIDTH, CELL_WIDTH, CELL_HEIGHT = 136, 131, 26 -- the columns fill the width up to the scroll bar
local ROLE_WIDTH = 24 -- space to the left of each name for the role icon
local LIST_WIDTH = NAME_WIDTH + 4 * CELL_WIDTH
local SCROLL_BAR_SPACE = 18 -- the bar is 8 wide, with a gap of 6 to the list

local WARNING_ICON = "Interface\\DialogFrame\\UI-Dialog-Icon-AlertNew"
local LOCK_ATLAS, LOCK_HEIGHT = "QuestSharing-Padlock", 14

-- Colors of a slot the player can change, and of one they can't.
local EDITABLE_COLOR, LOCKED_COLOR = { 1, 1, 1, 0.10 }, { 1, 1, 1, 0.03 }

local panel

local function ShortName(name)
	return Roster.ShortName(Group.Shown().roster, name)
end

--- Returns the editor and time of a change, such as "Mira at 20:41".
local function Credit(cell)
	return L.CREDIT:format(ShortName(cell.by), date("%H:%M", cell.at))
end

-------------------------------------------------------------------------------
-- Cells
-------------------------------------------------------------------------------

--- Creates the lock shown in a locked slot and beside the names of shamans the player can't change.
local function NewLock(parent, layer)
	local lock = parent:CreateTexture(nil, layer)
	lock:SetAtlas(LOCK_ATLAS)
	local info = C_Texture.GetAtlasInfo(LOCK_ATLAS)
	lock:SetSize(info and LOCK_HEIGHT * info.width / info.height or LOCK_HEIGHT, LOCK_HEIGHT)
	return lock
end

local function OpenMenu(cell)
	local name, element = cell.name, cell.element
	ns.Menus.Open(cell, function(root)
		local group = Group.Shown()
		local known = group.known[name]
		local function IsSelected(key)
			return group.plan:Choice(name, element) == key
		end
		local function Select(key)
			Group.Edit(name, element, key)
		end

		root:CreateTitle(L.MENU_TITLE:format(ShortName(name), L[element]))
		if not Group.IsLocked(name, element) then -- a locked slot always has a totem or Own Choice
			root:CreateRadio(L.NOT_SET, IsSelected, Select, Assignments.CLEARED)
		end
		root:CreateRadio(L.OWN_CHOICE, IsSelected, Select, Assignments.OWN_CHOICE)
		local function IsUnlearned(totem)
			return known ~= nil and not known[totem.key]
		end
		Widgets.AddTotems(root, element, function(totem)
			return not Options.Get("hideUnlearned") or not IsUnlearned(totem) or IsSelected(totem.key)
		end, function(totem)
			local label = Widgets.TotemLabel(totem.key)
			root:CreateRadio(
				IsUnlearned(totem) and L.MENU_UNKNOWN:format(label) or label,
				IsSelected,
				Select,
				totem.key
			)
		end)
	end)
end

local function BuildTooltip(cell)
	local group = Group.Shown()
	local isLocked = Group.IsLocked(cell.name, cell.element)
	local choice = group.plan:Choice(cell.name, cell.element)
	local assigned = not isLocked and group.plan:Cell(cell.name, cell.element) or nil

	GameTooltip:SetText(Widgets.ChoiceName(choice), 1, 1, 1)
	GameTooltip:AddLine(L.TIP_CELL:format(cell.name, L[cell.element]))
	if choice == Assignments.OWN_CHOICE then
		GameTooltip:AddLine(L.TIP_OWN_CHOICE, 0.8, 0.8, 0.8, true)
	elseif choice == Assignments.CLEARED then
		GameTooltip:AddLine(L.TIP_NOT_SET, 0.8, 0.8, 0.8, true)
	end
	if cell.problem then
		local problem = cell.problem
		local subject = problem.other and ShortName(problem.other)
		if problem.kind == "avoid" then
			subject = EncounterStrip.Selected().name
		end
		local red, green, blue = unpack(ns.Colors.Get().text[problem.severity])
		GameTooltip:AddLine(
			L["PROBLEM_" .. problem.kind]:format(subject, problem.totem and Widgets.TotemName(problem.totem)),
			red,
			green,
			blue,
			true
		)
	end
	if isLocked then
		GameTooltip:AddLine(
			Group.CanEditSlot(cell.name, cell.element) and L.TIP_SLOT_LOCKED_MINE or L.TIP_SLOT_LOCKED,
			0.8,
			0.8,
			0.8,
			true
		)
	end
	local isIgnored, reason = Group.IgnoresAssignments(cell.name, assigned and assigned.by)
	if isIgnored and not isLocked then
		GameTooltip:AddLine(
			cell.name == group.roster.me and L["IGNORING_" .. reason] .. " " .. L.TIP_IGNORED
				or L["TIP_IGNORES_" .. reason],
			0.8,
			0.8,
			0.8,
			true
		)
	end
	if assigned then
		GameTooltip:AddLine(L.TIP_CHANGED_BY:format(Credit(assigned)), 0.8, 0.8, 0.8)
	end
	if not Group.CanEditSlot(cell.name, cell.element) then
		if not isLocked then
			GameTooltip:AddLine(L.TIP_LOCKED, 0.6, 0.6, 0.6, true)
		end
		return
	end
	GameTooltip:AddLine(L.TIP_CLICK, 0.4, 0.9, 0.4, true)
	if Options.Get("shiftOwnChoice") then
		GameTooltip:AddLine(L.TIP_SHIFT_CLICK, 0.4, 0.9, 0.4, true)
	end
end

local function NewCell(row, column, element)
	local cell = CreateFrame("Button", nil, row)
	cell:SetSize(CELL_WIDTH - 4, CELL_HEIGHT)
	cell:SetPoint("LEFT", NAME_WIDTH + (column - 1) * CELL_WIDTH, 0)
	cell.element = element

	cell.background = cell:CreateTexture(nil, "BACKGROUND")
	cell.background:SetAllPoints()
	cell.icon = cell:CreateTexture(nil, "ARTWORK")
	cell.icon:SetSize(20, 20)
	cell.icon:SetPoint("LEFT", 3, 0)
	cell.warning = cell:CreateTexture(nil, "OVERLAY")
	cell.warning:SetSize(18, 18)
	cell.warning:SetPoint("RIGHT", -2, 0)
	cell.warning:SetTexture(WARNING_ICON)
	cell.lock = NewLock(cell, "OVERLAY")
	cell.lock:SetPoint("CENTER", cell.warning)
	cell.label = cell:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	cell.label:SetPoint("LEFT", 27, 0)
	cell.label:SetJustifyH("LEFT")
	cell.label:SetWordWrap(false)

	cell.highlight = cell:CreateTexture(nil, "HIGHLIGHT")
	cell.highlight:SetAllPoints()
	cell.highlight:SetTexture("Interface\\Buttons\\UI-Listbox-Highlight2")
	cell.highlight:SetBlendMode("ADD")
	cell:SetScript("OnClick", function(self)
		if not Group.CanEditSlot(self.name, self.element) then
			return
		elseif IsShiftKeyDown() and Options.Get("shiftOwnChoice") then
			Group.Edit(self.name, self.element, Assignments.OWN_CHOICE)
			self:GetScript("OnEnter")(self) -- the mouse is still over the slot, so update its tooltip
		else
			OpenMenu(self)
		end
	end)
	Widgets.SetTooltip(cell, BuildTooltip)
	return cell
end

local function RefreshCell(cell, name, problem)
	cell.name, cell.problem = name, problem
	local key = Group.Shown().plan:Totem(name, cell.element)
	local assigned = Group.Shown().plan:Cell(name, cell.element)
	local isLocked = Group.IsLocked(name, cell.element)
	local editable = Group.CanEditSlot(name, cell.element)
	local isIgnored = not isLocked and Group.IgnoresAssignments(name, assigned and assigned.by)

	cell.background:SetColorTexture(
		unpack(problem and ns.Colors.Get().problem[problem.severity] or editable and EDITABLE_COLOR or LOCKED_COLOR)
	)
	cell.highlight:SetShown(editable) -- only slots the player can change light up under the mouse
	cell.icon:SetShown(key ~= nil)
	-- The lock takes the place of the warning sign. The background still has the color of the problem.
	cell.warning:SetShown(problem ~= nil and not isLocked)
	cell.lock:SetShown(isLocked)
	cell.label:SetWidth(CELL_WIDTH - 32 - ((problem or isLocked) and 20 or 0))
	if key then
		cell.icon:SetTexture(Spells.Icon(key) or Widgets.EMPTY_ICON)
		cell.icon:SetDesaturated(isIgnored)
		cell.icon:SetAlpha(isIgnored and 0.5 or 1)
		cell.label:SetText(Widgets.TotemName(key))
		local shade = isIgnored and 0.5 or 1
		cell.label:SetTextColor(shade, shade, shade)
	else
		local choice = Group.Shown().plan:Choice(name, cell.element)
		local shade = choice == Assignments.OWN_CHOICE and 0.75 or 0.45
		cell.label:SetText(Widgets.ChoiceName(choice))
		cell.label:SetTextColor(shade, shade, shade)
	end
end

-------------------------------------------------------------------------------
-- Rows
-------------------------------------------------------------------------------

--- Shows the full name, role and rank, which don't fit in the row, and why the row is locked.
local function BuildNameTooltip(row)
	local member = Group.Shown().roster.members[row.name]
	if not member then
		return
	end
	GameTooltip:SetText(member.name, 1, 1, 1)
	if member.role then
		GameTooltip:AddLine(_G[member.role]) -- the role's name in the client's language
	end
	if member.rank == Roster.LEADER then
		GameTooltip:AddLine(L.RANK_LEADER, 0.8, 0.8, 0.8)
	elseif member.rank == Roster.ASSISTANT then
		GameTooltip:AddLine(L.RANK_ASSISTANT, 0.8, 0.8, 0.8)
	end
	local version = Group.OtherVersion(row.name)
	if version then
		GameTooltip:AddLine(
			version == Group.INCOMPATIBLE and L.TIP_INCOMPATIBLE or L.TIP_OLDER:format(version),
			1,
			0.5,
			0.2,
			true
		)
	end
	if not Group.CanEdit(row.name) then
		GameTooltip:AddLine(L.TIP_LOCKED, 0.6, 0.6, 0.6, true)
	end
end

local function NewRow(parent)
	local row = CreateFrame("Frame", nil, parent)
	row:SetSize(LIST_WIDTH, ROW_HEIGHT)

	row.nameArea = CreateFrame("Frame", nil, row)
	row.nameArea:SetPoint("LEFT")
	row.nameArea:SetSize(NAME_WIDTH - 4, ROW_HEIGHT)
	row.nameArea:EnableMouse(true)
	Widgets.SetTooltip(row.nameArea, function()
		BuildNameTooltip(row)
	end)
	ns.Gamepad.StopAt(row.nameArea)

	row.role = row:CreateTexture(nil, "ARTWORK")
	row.role:SetSize(16, 16)
	row.role:SetPoint("LEFT", 4, 0)
	row.label = row:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	row.label:SetJustifyH("LEFT")
	row.label:SetWordWrap(false)
	row.lock = NewLock(row, "ARTWORK")
	row.lock:SetPoint("RIGHT", row, "LEFT", NAME_WIDTH - 6, 0)
	row.note = row:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
	row.note:SetPoint("BOTTOMLEFT", ROLE_WIDTH, 3)
	row.cells = {}
	for column, element in ipairs(Totems.ELEMENTS) do
		row.cells[column] = NewCell(row, column, element)
	end
	return row
end

--- Returns the text below a shaman's name, or nil.
local function Note(shaman)
	local version = Group.OtherVersion(shaman.name)
	if not shaman.online then
		return L.NOTE_OFFLINE
	elseif version == Group.INCOMPATIBLE then
		return L.NOTE_INCOMPATIBLE
	elseif Group.LacksAddon(shaman.name) then
		return L.NOTE_NO_ADDON
	elseif Group.IgnoresAssignments(shaman.name) then
		return L.NOTE_IGNORES
	end
	return version and L.NOTE_OLDER
end

local function RefreshRow(row, shaman, problems)
	local note = Note(shaman)
	row.name = shaman.name
	row.role:SetShown(shaman.role ~= nil)
	if shaman.role then
		row.role:SetAtlas(GetMicroIconForRole(shaman.role))
	end
	local isLocked = not Group.CanEdit(shaman.name)
	row.lock:SetShown(isLocked)
	row.label:SetWidth(NAME_WIDTH - ROLE_WIDTH - (isLocked and LOCK_HEIGHT + 10 or 4))
	row.label:SetText(ShortName(shaman.name))
	row.label:ClearAllPoints()
	row.label:SetPoint("LEFT", ROLE_WIDTH, note and 6 or 0)
	if shaman.name == Group.Shown().roster.me then
		row.label:SetTextColor(1, 0.82, 0)
	else
		row.label:SetTextColor(1, 1, 1)
	end
	row.note:SetText(note or "")
	for _, cell in ipairs(row.cells) do
		RefreshCell(cell, shaman.name, problems and problems[cell.element])
	end
end

local function NewHeading(parent)
	local heading = CreateFrame("Frame", nil, parent)
	heading:SetSize(LIST_WIDTH, GROUP_HEIGHT)
	heading.label = heading:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
	heading.label:SetPoint("LEFT", 4, 0)
	heading.note = heading:CreateFontString(nil, "ARTWORK", "GameFontDisable")
	heading.note:SetPoint("LEFT", NAME_WIDTH + 3, 0)
	heading.bar = heading:CreateTexture(nil, "ARTWORK")
	heading.bar:SetSize(LIST_WIDTH - 8, 1)
	heading.bar:SetPoint("BOTTOMLEFT", heading, "TOPLEFT", 4, GROUP_GAP / 2)
	heading.bar:SetColorTexture(1, 0.82, 0, 0.35)
	heading.chips = {}
	return heading
end

--- Returns the raid groups to list, in order. If `withEmpty` is true, groups without a shaman are
-- included.
local function GroupsToList(roster, withEmpty)
	local groups, seen = {}, {}
	for _, member in pairs(roster.members) do
		if (member.isShaman or withEmpty and member.online) and not seen[member.group] then
			seen[member.group] = true
			groups[#groups + 1] = member.group
		end
	end
	table.sort(groups)
	return groups
end

--- Positions the rows, with a heading for each group in a raid. Rows are reused.
local function RefreshList(roster, found)
	local list = panel.list
	local rows, headings, y = 0, 0, 0
	list.order = {}

	local function AddRows(group)
		local first = rows
		for _, shaman in ipairs(roster.shamans) do
			if not group or shaman.group == group then
				rows = rows + 1
				local row = list.rows[rows] or NewRow(list)
				list.rows[rows] = row
				row:SetPoint("TOPLEFT", 0, y)
				RefreshRow(row, shaman, found[shaman.name])
				row:Show()
				table.insert(list.order, row)
				y = y - ROW_HEIGHT
			end
		end
		return rows - first
	end

	if roster.inRaid then
		local perGroup = EncounterStrip.PerGroup()
		-- This doesn't depend on the encounter, so that no groups disappear when another one, or none, is
		-- selected. Without any shamans, there is a text in place of the list.
		local withEmpty = #roster.shamans > 0 and Options.Get("totemsByGroup")
		for _, group in ipairs(GroupsToList(roster, withEmpty)) do
			headings = headings + 1
			local heading = list.headings[headings] or NewHeading(list)
			list.headings[headings] = heading
			if headings > 1 then
				y = y - GROUP_GAP
			end
			heading.bar:SetShown(headings > 1)
			heading:SetPoint("TOPLEFT", 0, y)
			heading.label:SetText(L.GROUP:format(group))
			heading:Show()
			table.insert(list.order, heading)
			y = y - GROUP_HEIGHT
			local hasShaman = AddRows(group) > 0
			heading.note:SetText(hasShaman and "" or L.GROUP_NO_SHAMAN)
			EncounterStrip.RefreshGroup(heading, group, hasShaman and perGroup or {}, NAME_WIDTH, CELL_WIDTH)
		end
	else
		AddRows()
	end

	for index = rows + 1, #list.rows do
		list.rows[index]:Hide()
	end
	for index = headings + 1, #list.headings do
		list.headings[index]:Hide()
	end
	list:SetHeight(math.max(1, -y))
end

-------------------------------------------------------------------------------
-- Panel
-------------------------------------------------------------------------------

local function StatusText(count)
	local problem = Transport.Problem()
	if Group.IsPreview() then
		return L.BOARD_PREVIEW
	elseif problem then
		return L["SHARING_" .. problem]
	elseif Group.Unanswered() then
		return L.UNANSWERED:format(ShortName(Group.Unanswered()))
	elseif count == 1 then
		return L.CLASHES_ONE
	elseif count > 1 then
		return L.CLASHES:format(count)
	end
	return ""
end

local function Refresh()
	local group = Group.Shown()
	local roster = group.roster
	local encounter = EncounterStrip.Selected()
	local found, count = Conflicts.Find(
		roster.shamans,
		group.plan,
		group.known,
		encounter and encounter.avoid,
		ns.Covers.Find(group, encounter)
	)
	RefreshList(roster, found)
	panel.encounter:Refresh()
	ns.AutoFill.Refresh()
	ns.BulkEdit.Refresh()
	ns.Undo.Refresh()
	ns.WhisperButton.Refresh()

	local isEmpty = #roster.shamans == 0
	panel.empty:SetText(isEmpty and (roster.inGroup and L.BOARD_NO_SHAMANS or L.BOARD_SOLO) or "")
	panel.preview:SetShown(Group.IsPreview() or not roster.inGroup)
	panel.preview:SetText(Group.IsPreview() and L.PREVIEW_CLOSE or L.PREVIEW_OPEN)

	panel.status:SetText(StatusText(count))
	local name, element, cell = Group.LatestChange()
	if name then
		panel.latest:SetText(L.LATEST:format(ShortName(name), L[element], Widgets.ChoiceName(cell.totem), Credit(cell)))
	else
		panel.latest:SetText("")
	end
	ns.Gamepad.Update()
end

--- Returns the lines of buttons for the D-pad; see UI/Gamepad.lua.
local function GetLines()
	local lines = {
		{ panel.preview, panel.whisper, panel.options },
		EncounterStrip.GetLine(),
	}
	for _, frame in ipairs(panel.list.order) do
		local isHeading = frame.chips ~= nil
		local line = { unpack(frame.chips or frame.cells) }
		if not isHeading then
			table.insert(line, 1, frame.nameArea)
		end
		line.scroll, line.sameColumnOnly = panel.scroll, isHeading
		lines[#lines + 1] = line
	end
	local bulk = panel.bulk
	lines[#lines + 1] = { panel.fill, bulk.fillOwn, bulk.clearOwn, bulk.unsetAll, panel.undo, panel.redo }
	return lines
end

--- Turns the example raid on or off.
function Board.TogglePreview()
	Group.SetPreview(not Group.IsPreview() and ns.Preview.Create() or nil)
end

function Board.Create(window)
	Options.OnChange("totemsByGroup", Group.NotifyChanged)
	panel = CreateFrame("Frame", nil, window)
	panel:SetScript("OnHide", ns.History.OnBoardClosed)
	panel.Refresh, panel.GetLines = Refresh, GetLines

	local intro = Widgets.NewText(panel, "GameFontHighlightSmall", 70, -32, L.BOARD_INTRO)
	intro:SetWidth(Board.WIDTH - 240)

	panel.preview = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
	panel.preview:SetSize(110, 22)
	panel.preview:SetPoint("TOPRIGHT", -38, -30)
	panel.preview:SetScript("OnClick", Board.TogglePreview)
	panel.whisper = ns.WhisperButton.Create(panel) -- never shown at the same time as the button above
	panel.whisper:SetPoint("TOPRIGHT", -38, -30)

	panel.options = Widgets.NewGearButton(panel, "board")

	panel.encounter = EncounterStrip.Create(panel, 12, STRIP_TOP, Board.WIDTH - 24)
	panel.start = panel.encounter.picker

	for column, element in ipairs(Totems.ELEMENTS) do
		Widgets.NewText(
			panel,
			"GameFontNormalSmall",
			14 + NAME_WIDTH + (column - 1) * CELL_WIDTH + 3,
			LIST_TOP + 14,
			L[element]
		)
	end

	local inset = CreateFrame("Frame", nil, panel, "InsetFrameTemplate")
	inset:SetPoint("TOPLEFT", 8, LIST_TOP)
	inset:SetPoint("BOTTOMRIGHT", -8, LIST_BOTTOM)

	local scroll = CreateFrame("ScrollFrame", nil, inset, "ScrollFrameTemplate")
	scroll:SetPoint("TOPLEFT", 6, -5)
	scroll:SetPoint("BOTTOMRIGHT", -SCROLL_BAR_SPACE, 5)
	scroll.ScrollBar:SetHideIfUnscrollable(true)
	ns.Gamepad.Skip(scroll.ScrollBar)
	panel.scroll = scroll
	panel.list = CreateFrame("Frame", nil, scroll)
	panel.list:SetSize(LIST_WIDTH, 1)
	panel.list.rows, panel.list.headings = {}, {}
	scroll:SetScrollChild(panel.list)

	panel.empty = inset:CreateFontString(nil, "ARTWORK", "GameFontDisable")
	panel.empty:SetPoint("CENTER")
	panel.empty:SetWidth(Board.WIDTH - 120)

	panel.status = Widgets.NewText(panel, "GameFontNormalSmall", 14, -(Board.HEIGHT - 40), "")
	panel.latest = Widgets.NewText(panel, "GameFontHighlightSmall", 14, -(Board.HEIGHT - 24), "")
	panel.fill = ns.AutoFill.Create(panel)
	panel.bulk = ns.BulkEdit.Create(panel)
	local previous
	for _, button in ipairs({ panel.fill, panel.bulk.fillOwn, panel.bulk.clearOwn, panel.bulk.unsetAll }) do
		if previous then
			button:SetPoint("LEFT", previous, "RIGHT", 6, 0)
		else
			button:SetPoint("BOTTOMLEFT", 10, 47)
		end
		previous = button
	end
	panel.undo, panel.redo = ns.Undo.Create(panel) -- on their own side, away from the other buttons
	panel.redo:SetPoint("BOTTOMRIGHT", -10, 47)
	panel.undo:SetPoint("RIGHT", panel.redo, "LEFT", -6, 0)
	for _, text in ipairs({ panel.status, panel.latest }) do
		text:SetWidth(Board.WIDTH - 28)
		text:SetWordWrap(false)
	end
	return panel
end
