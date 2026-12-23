local _, ns = ...

--- The raid board: every shaman's totems, who chose them, and where they clash.

local Board = { WIDTH = 700, HEIGHT = 502 }
ns.Board = Board

local L = ns.L
local Assignments = ns.Assignments
local Conflicts, EncounterStrip, Group = ns.Conflicts, ns.EncounterStrip, ns.Group
local Options, Roster = ns.Options, ns.Roster
local Spells, Totems, Transport, Widgets = ns.Spells, ns.Totems, ns.Transport, ns.Widgets

local STRIP_TOP, LIST_TOP, LIST_BOTTOM = -60, -108, 74
local ROW_HEIGHT, GROUP_HEIGHT = 30, 28
local GROUP_GAP = 12 -- between raid groups, with a bar in the middle
local NAME_WIDTH, CELL_WIDTH, CELL_HEIGHT = 136, 123, 26
local ROLE_WIDTH = 24 -- space before each name for the role icon
local LIST_WIDTH = NAME_WIDTH + 4 * CELL_WIDTH

local WARNING_ICON = "Interface\\DialogFrame\\UI-Dialog-Icon-AlertNew"

local EDITABLE_COLOR, LOCKED_COLOR = { 1, 1, 1, 0.10 }, { 1, 1, 1, 0.03 }
local PROBLEM_COLOR = {
	avoid = { 0.9, 0.15, 0.1, 0.35 },
	duplicate = { 0.9, 0.15, 0.1, 0.35 },
	exclusive = { 1, 0.6, 0.1, 0.3 },
	unknown = { 0.6, 0.6, 0.6, 0.25 },
}

local panel

local function ShortName(name)
	return Roster.ShortName(Group.Shown().roster, name)
end

--- "Mira at 20:41"
local function Credit(cell)
	return L.CREDIT:format(ShortName(cell.by), date("%H:%M", cell.at))
end

-------------------------------------------------------------------------------
-- Cells
-------------------------------------------------------------------------------

local function OpenMenu(cell)
	local name, element = cell.name, cell.element
	MenuUtil.CreateContextMenu(cell, function(_, root)
		local group = Group.Shown()
		local known = group.known[name]
		local function IsSelected(key)
			return group.plan:Choice(name, element) == key
		end
		local function Select(key)
			Group.Edit(name, element, key)
		end

		root:CreateTitle(L.MENU_TITLE:format(ShortName(name), L[element]))
		root:CreateRadio(L.NOT_SET, IsSelected, Select, Assignments.CLEARED)
		root:CreateRadio(L.OWN_CHOICE, IsSelected, Select, Assignments.OWN_CHOICE)
		local function IsUnlearned(totem)
			return known ~= nil and not known[totem.key]
		end
		Widgets.AddTotems(root, element, function(totem)
			return not Options.Get("hideUnlearned") or not IsUnlearned(totem) or IsSelected(totem.key)
		end, function(totem)
			local label = Widgets.TotemLabel(totem.key)
			root:CreateRadio(IsUnlearned(totem) and L.MENU_UNKNOWN:format(label) or label, IsSelected, Select, totem.key)
		end)
	end)
end

local function BuildTooltip(cell)
	local group = Group.Shown()
	local choice = group.plan:Choice(cell.name, cell.element)
	local assigned = group.plan:Cell(cell.name, cell.element)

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
		GameTooltip:AddLine(L["PROBLEM_" .. problem.kind]:format(
			subject, problem.totem and Widgets.TotemName(problem.totem)), 1, 0.5, 0.2, true)
	end
	if assigned then
		GameTooltip:AddLine(L.TIP_CHANGED_BY:format(Credit(assigned)), 0.8, 0.8, 0.8)
	end
	local canEdit = Group.CanEdit(cell.name)
	GameTooltip:AddLine(canEdit and L.TIP_CLICK or L.TIP_LOCKED, 0.4, 0.9, 0.4, true)
	if canEdit and Options.Get("shiftOwnChoice") then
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
	cell.label = cell:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	cell.label:SetPoint("LEFT", 27, 0)
	cell.label:SetJustifyH("LEFT")
	cell.label:SetWordWrap(false)

	cell:SetHighlightTexture("Interface\\Buttons\\UI-Listbox-Highlight2", "ADD")
	cell:SetScript("OnClick", function(self)
		if not Group.CanEdit(self.name) then
			return
		elseif IsShiftKeyDown() and Options.Get("shiftOwnChoice") then
			Group.Edit(self.name, self.element, Assignments.OWN_CHOICE)
			self:GetScript("OnEnter")(self) -- the mouse is still here, so update the tooltip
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
	local editable = Group.CanEdit(name)

	cell.background:SetColorTexture(unpack(
		problem and PROBLEM_COLOR[problem.kind] or editable and EDITABLE_COLOR or LOCKED_COLOR))
	cell.icon:SetShown(key ~= nil)
	cell.warning:SetShown(problem ~= nil)
	cell.label:SetWidth(CELL_WIDTH - 32 - (problem and 20 or 0))
	if key then
		cell.icon:SetTexture(Spells.Icon(key) or Widgets.EMPTY_ICON)
		cell.label:SetText(Widgets.TotemName(key))
		cell.label:SetTextColor(1, 1, 1)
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

--- Full name, role and rank, since the row itself is short of space.
local function BuildNameTooltip(row)
	local member = Group.Shown().roster.members[row.name]
	if not member then
		return
	end
	GameTooltip:SetText(member.name, 1, 1, 1)
	if member.role then
		GameTooltip:AddLine(_G[member.role]) -- the game's own word for it
	end
	if member.rank == Roster.LEADER then
		GameTooltip:AddLine(L.RANK_LEADER, 0.8, 0.8, 0.8)
	elseif member.rank == Roster.ASSISTANT then
		GameTooltip:AddLine(L.RANK_ASSISTANT, 0.8, 0.8, 0.8)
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

	row.role = row:CreateTexture(nil, "ARTWORK")
	row.role:SetSize(16, 16)
	row.role:SetPoint("LEFT", 4, 0)
	row.label = row:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	row.label:SetWidth(NAME_WIDTH - ROLE_WIDTH - 4)
	row.label:SetJustifyH("LEFT")
	row.label:SetWordWrap(false)
	row.note = row:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
	row.note:SetPoint("BOTTOMLEFT", ROLE_WIDTH, 3)
	row.cells = {}
	for column, element in ipairs(Totems.ELEMENTS) do
		row.cells[column] = NewCell(row, column, element)
	end
	return row
end

local function RefreshRow(row, shaman, problems)
	local note = not shaman.online and L.NOTE_OFFLINE or Group.LacksAddon(shaman.name) and L.NOTE_NO_ADDON or nil
	row.name = shaman.name
	row.role:SetShown(shaman.role ~= nil)
	if shaman.role then
		row.role:SetAtlas(GetMicroIconForRole(shaman.role))
	end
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

--- The raid groups to list, in order: those with a shaman. When each group is to have its own
-- totems, also those without, because nobody can cover them.
local function GroupsToList(roster, withEmpty)
	local groups, seen = {}, {}
	for _, member in pairs(roster.members) do
		if (member.isShaman or withEmpty) and not seen[member.group] then
			seen[member.group] = true
			groups[#groups + 1] = member.group
		end
	end
	table.sort(groups)
	return groups
end

--- Lays out the shamans, in a raid under a heading for each group. Rows are reused.
local function RefreshList(roster, found)
	local list = panel.list
	local rows, headings, y = 0, 0, 0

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
				y = y - ROW_HEIGHT
			end
		end
		return rows - first
	end

	if roster.inRaid then
		local perGroup = EncounterStrip.PerGroup()
		for _, group in ipairs(GroupsToList(roster, #perGroup > 0)) do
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
			y = y - GROUP_HEIGHT
			local hasShaman = AddRows(group) > 0
			heading.note:SetText(hasShaman and "" or L.GROUP_NO_SHAMAN)
			EncounterStrip.RefreshGroup(heading, group, hasShaman and perGroup or {}, NAME_WIDTH, 4 * CELL_WIDTH)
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
	local found, count = Conflicts.Find(roster.shamans, group.plan, group.known, encounter and encounter.avoid)
	RefreshList(roster, found)
	panel.encounter:Refresh()
	ns.FillGaps.Refresh()
	ns.BulkEdit.Refresh()

	local isEmpty = #roster.shamans == 0
	panel.empty:SetText(isEmpty and (roster.inGroup and L.BOARD_NO_SHAMANS or L.BOARD_SOLO) or "")
	panel.preview:SetShown(Group.IsPreview() or not roster.inGroup)
	panel.preview:SetText(Group.IsPreview() and L.PREVIEW_CLOSE or L.PREVIEW_OPEN)

	panel.status:SetText(StatusText(count))
	local name, element, cell = Group.LatestChange()
	if name then
		panel.latest:SetText(L.LATEST:format(ShortName(name), L[element],
			Widgets.ChoiceName(cell.totem), Credit(cell)))
	else
		panel.latest:SetText("")
	end
end

--- Switches the example raid on or off.
function Board.TogglePreview()
	Group.SetPreview(not Group.IsPreview() and ns.Preview.Create() or nil)
end

local function BuildOptionsMenu(_, root)
	root:CreateTitle(L.OPTIONS)
	for _, option in ipairs(Options.LIST) do
		root:CreateCheckbox(L["OPTION_" .. option], function()
			return Options.Get(option)
		end, function()
			Options.Set(option, not Options.Get(option))
		end)
	end
end

function Board.Create(window)
	Options.OnChange("totemsByGroup", Group.NotifyChanged)
	panel = CreateFrame("Frame", nil, window)
	panel:Hide() -- until the window selects it, so that OnShow also runs the first time
	panel:SetScript("OnShow", EncounterStrip.SelectTarget)
	panel.Refresh = Refresh

	local intro = Widgets.NewText(panel, "GameFontHighlightSmall", 70, -32, L.BOARD_INTRO)
	intro:SetWidth(Board.WIDTH - 240)

	panel.preview = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
	panel.preview:SetSize(110, 22)
	panel.preview:SetPoint("TOPRIGHT", -38, -30)
	panel.preview:SetScript("OnClick", Board.TogglePreview)

	panel.options = CreateFrame("DropdownButton", nil, panel, "UIPanelIconDropdownButtonTemplate")
	panel.options:SetPoint("TOPRIGHT", -15, -33)
	panel.options:SetupMenu(BuildOptionsMenu)
	Widgets.SetTooltip(panel.options, function()
		GameTooltip:SetText(L.OPTIONS)
	end)

	panel.encounter = EncounterStrip.Create(panel, 12, STRIP_TOP, Board.WIDTH - 24)

	for column, element in ipairs(Totems.ELEMENTS) do
		Widgets.NewText(panel, "GameFontNormalSmall", 14 + NAME_WIDTH + (column - 1) * CELL_WIDTH + 3,
			LIST_TOP + 14, L[element])
	end

	local inset = CreateFrame("Frame", nil, panel, "InsetFrameTemplate")
	inset:SetPoint("TOPLEFT", 8, LIST_TOP)
	inset:SetPoint("BOTTOMRIGHT", -8, LIST_BOTTOM)

	local scroll = CreateFrame("ScrollFrame", nil, inset, "ScrollFrameTemplate")
	scroll:SetPoint("TOPLEFT", 6, -5)
	scroll:SetPoint("BOTTOMRIGHT", -24, 5)
	scroll.ScrollBar:SetHideIfUnscrollable(true)
	panel.list = CreateFrame("Frame", nil, scroll)
	panel.list:SetSize(LIST_WIDTH, 1)
	panel.list.rows, panel.list.headings = {}, {}
	scroll:SetScrollChild(panel.list)

	panel.empty = inset:CreateFontString(nil, "ARTWORK", "GameFontDisable")
	panel.empty:SetPoint("CENTER")
	panel.empty:SetWidth(Board.WIDTH - 120)

	panel.status = Widgets.NewText(panel, "GameFontNormalSmall", 14, -(Board.HEIGHT - 40), "")
	panel.latest = Widgets.NewText(panel, "GameFontHighlightSmall", 14, -(Board.HEIGHT - 24), "")
	panel.fill = ns.FillGaps.Create(panel)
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
	for _, text in ipairs({ panel.status, panel.latest }) do
		text:SetWidth(Board.WIDTH - 28)
		text:SetWordWrap(false)
	end
	return panel
end
