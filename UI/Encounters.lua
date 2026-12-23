local _, ns = ...

--- The encounter bar above the raid board. The player selects an encounter, and the bar shows
-- which of its recommended totems are assigned. Clicking a totem assigns it.
--
-- If the "totemsByGroup" option is on, group-only totems are shown in the heading of each raid
-- group instead. The board calls RefreshGroup for each heading.
--
-- The selected encounter is not shared with the group.

local EncounterStrip = {}
ns.EncounterStrip = EncounterStrip

local L = ns.L
local Coverage, Encounters, Group = ns.Coverage, ns.Encounters, ns.Group
local Roster, Totems, Widgets = ns.Roster, ns.Totems, ns.Widgets

local PICKER_WIDTH, STRIP_HEIGHT = 216, 26
local CHIP_WIDTH, CHIP_GAP, SECTION_GAP = 44, 4, 18
local LIST_WIDTH, LIST_HEIGHT, LINE_HEIGHT = 300, 330, 20

local STATE_ICON = {
	covered = "Interface\\RaidFrame\\ReadyCheck-Ready",
	partial = "Interface\\RaidFrame\\ReadyCheck-Waiting",
	missing = "Interface\\RaidFrame\\ReadyCheck-NotReady",
}
-- Only a missing counter is shown in a strong color.
local COUNTER_COLOR = {
	covered = { 0.2, 0.7, 0.2, 0.3 },
	partial = { 1, 0.7, 0.1, 0.3 },
	missing = { 0.9, 0.15, 0.1, 0.45 },
}
local ALWAYS_COLOR = { 1, 1, 1, 0.08 }
local GOOD, BAD = { 0.4, 0.9, 0.4 }, { 1, 0.3, 0.2 } -- tooltip text colors
local AVOID_ICON = "Interface\\Buttons\\UI-GroupLoot-Pass-Up"
local KILLED_ICON = "Interface\\RaidFrame\\ReadyCheck-NotReady"

local strip

local function ShortName(name)
	return Roster.ShortName(Group.Shown().roster, name)
end

--- Returns the selected encounter, or nil.
local function Selected()
	local id = ns.Settings.account.encounter or (Group.IsPreview() and ns.Preview.ENCOUNTER)
	return id and Encounters.byId[id]
end
EncounterStrip.Selected = Selected

local function Select(id)
	ns.Settings.account.encounter = id
	if strip then
		strip.popup:Hide()
	end
	Group.NotifyChanged() -- the board's warnings and headings depend on the encounter
end

--- Selects the encounter of a living boss, if the player is the leader or an assistant.
local function SelectUnit(unit)
	local roster = Group.Shown().roster
	if Group.IsPreview() or not roster.inGroup or not Roster.IsLeading(roster, roster.me) then
		return
	end
	local guid = UnitGUID(unit)
	if issecretvalue(guid) or not guid or UnitIsDead(unit) then
		return -- the client can hide a unit's identity, for example during an encounter
	end
	local kind, _, _, _, _, npc = strsplit("-", guid)
	local encounter = (kind == "Creature" or kind == "Vehicle") and Encounters.byNPC[tonumber(npc)]
	if encounter and encounter ~= Selected() then
		Select(encounter.id)
	end
end

--- Selects the encounter of the targeted boss. The board calls this only when it opens, so that a
-- change of target doesn't affect a board that is in use.
function EncounterStrip.SelectTarget()
	SelectUnit("target")
end

--- Returns the recommendations to show in each raid group's heading. Empty if they are all shown
-- in the encounter bar.
function EncounterStrip.PerGroup()
	local list = {}
	local encounter = Selected()
	if encounter and ns.Options.Get("totemsByGroup") and Group.Shown().roster.inRaid then
		for _, advice in ipairs(Encounters.Advice(encounter)) do
			if Encounters.IsPerGroup(advice) then
				list[#list + 1] = advice
			end
		end
	end
	return list
end

-------------------------------------------------------------------------------
-- Recommended totems
-------------------------------------------------------------------------------

--- True if a chip's menu can include this shaman. The player must be allowed to edit them, and
-- they must be in the chip's raid group, if it has one. For a totem to avoid, only shamans who
-- have it assigned are included.
local function IsOffered(chip, shaman)
	local key = chip.advice.keys[1]
	return Group.CanEdit(shaman.name) and (not chip.group or shaman.group == chip.group)
		and (not chip.advice.avoid or Group.Shown().plan:Totem(shaman.name, Totems.byKey[key].element) == key)
end

local function CanClick(chip)
	for _, shaman in ipairs(Group.Shown().roster.shamans) do
		if IsOffered(chip, shaman) then
			return true
		end
	end
	return false
end

--- Adds one menu entry per shaman, showing the totem it would replace. Shamans with nothing
-- assigned for the element are listed first.
local function AddShamans(root, chip, key)
	local group = Group.Shown()
	local element = Totems.byKey[key].element
	local free, busy = {}, {}
	for _, shaman in ipairs(group.roster.shamans) do
		local known = group.known[shaman.name]
		if IsOffered(chip, shaman) and (chip.advice.avoid or not known or known[key]) then
			local current = group.plan:Totem(shaman.name, element)
			local isOwnChoice = group.plan:Choice(shaman.name, element) == ns.Assignments.OWN_CHOICE
			local replaces = isOwnChoice and L.OWN_CHOICE
				or current and current ~= key and Widgets.TotemName(current) or nil
			local list = replaces and busy or free
			list[#list + 1] = { shaman = shaman, replaces = replaces }
		end
	end

	local function Add(entry)
		local name = entry.shaman.name
		local label = ShortName(name)
		if group.roster.inRaid and not chip.group then
			label = L.ASSIGN_IN_GROUP:format(label, entry.shaman.group)
		end
		if entry.replaces then
			label = L.ASSIGN_REPLACES:format(label, entry.replaces)
		end
		root:CreateCheckbox(label, function()
			return Group.Shown().plan:Totem(name, element) == key
		end, function()
			local isAssigned = Group.Shown().plan:Totem(name, element) == key
			Group.Edit(name, element, not isAssigned and key or nil)
		end)
	end
	for _, entry in ipairs(free) do
		Add(entry)
	end
	for _, entry in ipairs(busy) do
		Add(entry)
	end
	if #free + #busy == 0 then
		root:CreateTitle(L.ASSIGN_NOBODY)
	end
end

local function OpenAssignMenu(chip)
	MenuUtil.CreateContextMenu(chip, function(_, root)
		for _, key in ipairs(chip.advice.keys) do
			root:CreateTitle((chip.advice.avoid and L.ASSIGN_REMOVE or L.ASSIGN_TITLE):format(Widgets.TotemName(key)))
			AddShamans(root, chip, key)
		end
	end)
end

--- Returns the reason for a recommendation, such as "Removes Bloom".
local function Reason(advice)
	if not advice.spells then
		return L.COUNTER_always
	end
	local spells = {}
	for index, id in ipairs(advice.spells) do
		spells[index] = C_Spell.GetSpellName(id) or "?"
	end
	local text = advice.avoid and L.COUNTER_avoid
		or Encounters.IsPerGroup(advice) and L.COUNTER_removes
		or L.COUNTER_reduces
	return text:format(table.concat(spells, ", "))
end

local function BuildChipTooltip(chip)
	local advice, coverage = chip.advice, chip.coverage
	local names = {}
	for index, key in ipairs(advice.keys) do
		names[index] = Widgets.TotemName(key)
	end
	GameTooltip:SetText(table.concat(names, L.OR), 1, 1, 1)
	GameTooltip:AddLine(Reason(advice), 1, 0.82, 0, true)

	-- A totem to avoid is in order when nobody has it assigned.
	if coverage.state == "missing" then
		local text = chip.group and L.COVERAGE_group:format(chip.group) or L.COVERAGE_missing
		GameTooltip:AddLine(text, unpack(advice.avoid and GOOD or BAD))
	end
	local red, green, blue = unpack(advice.avoid and BAD or GOOD)
	for _, entry in ipairs(coverage.by) do
		GameTooltip:AddDoubleLine(ShortName(entry.shaman.name), L.GROUP:format(entry.shaman.group),
			red, green, blue, 0.8, 0.8, 0.8)
	end
	if coverage.state == "partial" and not advice.avoid then
		GameTooltip:AddLine(L.COVERAGE_partial:format(table.concat(coverage.open, ", ")), 1, 0.7, 0.1, true)
	end
	if CanClick(chip) then
		GameTooltip:AddLine(advice.avoid and L.TIP_REMOVE or L.TIP_ASSIGN, 0.4, 0.9, 0.4)
	end
end

local function NewChip(parent)
	local chip = CreateFrame("Button", nil, parent)
	chip.background = chip:CreateTexture(nil, "BACKGROUND")
	chip.background:SetAllPoints()
	chip.icon = chip:CreateTexture(nil, "ARTWORK")
	chip.icon:SetSize(20, 20)
	chip.icon:SetPoint("LEFT", 3, 0)
	chip.mark = chip:CreateTexture(nil, "ARTWORK")
	chip.mark:SetSize(15, 15)
	chip.mark:SetPoint("RIGHT", -3, 0)
	chip.label = chip:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	chip.label:SetPoint("LEFT", 27, 0)
	chip.label:SetPoint("RIGHT", chip.mark, "LEFT", -2, 0)
	chip.label:SetJustifyH("LEFT")
	chip.label:SetWordWrap(false)
	chip:SetHighlightTexture("Interface\\Buttons\\UI-Listbox-Highlight2", "ADD")
	chip:SetScript("OnClick", function(self)
		if CanClick(self) then
			OpenAssignMenu(self)
		end
	end)
	Widgets.SetTooltip(chip, BuildChipTooltip)
	return chip
end

--- Updates a chip. `group` is the raid group it stands for, or nil for the whole raid.
local function RefreshChip(chip, advice, group)
	local shown = Group.Shown()
	chip.advice, chip.group = advice, group
	chip.coverage = Coverage.Check(advice.keys, shown.roster, shown.plan, shown.known)
	if group then
		chip.coverage = Coverage.InGroup(chip.coverage, group)
	end
	local state = chip.coverage.state
	-- Of several alternatives, show the one that is assigned.
	local assigned = chip.coverage.by[1]
	local key = assigned and assigned.key or advice.keys[1]

	chip.icon:SetTexture(ns.Spells.Icon(key) or Widgets.EMPTY_ICON)
	chip.icon:SetDesaturated(state == "missing")
	chip.label:SetText(group and Widgets.TotemName(key) or "")
	local color = advice.spells and COUNTER_COLOR[state] or ALWAYS_COLOR
	if advice.avoid then
		chip.mark:SetTexture(AVOID_ICON)
		color = state == "missing" and ALWAYS_COLOR or COUNTER_COLOR.missing
	else
		chip.mark:SetTexture(STATE_ICON[state])
	end
	chip.background:SetColorTexture(unpack(color))
	chip:Show()
end

local function GetChip(parent, index)
	parent.chips[index] = parent.chips[index] or NewChip(parent)
	return parent.chips[index]
end

local function HideChipsAfter(parent, count)
	for index = count + 1, #parent.chips do
		parent.chips[index]:Hide()
	end
end

local function RefreshChips(encounter)
	local perGroup = #EncounterStrip.PerGroup() > 0
	local count, x, previous = 0, PICKER_WIDTH + 12, nil
	for _, advice in ipairs(encounter and Encounters.Advice(encounter) or {}) do
		if not (perGroup and Encounters.IsPerGroup(advice)) then
			count = count + 1
			-- Leave a gap between the general recommendations, the counters and the totems to
			-- avoid.
			if previous and (not previous.spells ~= not advice.spells or not previous.avoid ~= not advice.avoid) then
				x = x + SECTION_GAP
			end
			previous = advice
			local chip = GetChip(strip, count)
			chip:SetSize(CHIP_WIDTH, STRIP_HEIGHT)
			chip:SetPoint("LEFT", x, 0)
			RefreshChip(chip, advice)
			x = x + CHIP_WIDTH + CHIP_GAP
		end
	end
	HideChipsAfter(strip, count)
end

--- Shows the group-only totems in a raid group's heading. `heading` is a frame with a `chips`
-- table. The chips start at `left` and share `width`.
function EncounterStrip.RefreshGroup(heading, group, list, left, width)
	local chipWidth = math.floor(width / math.max(#list, 3))
	for index, advice in ipairs(list) do
		local chip = GetChip(heading, index)
		chip:SetSize(chipWidth - CHIP_GAP, STRIP_HEIGHT - 4)
		chip:SetPoint("LEFT", left + (index - 1) * chipWidth, 0)
		RefreshChip(chip, advice, group)
	end
	HideChipsAfter(heading, #list)
end

-------------------------------------------------------------------------------
-- Encounter list
-------------------------------------------------------------------------------

local function NewLine(parent)
	local line = CreateFrame("Button", nil, parent)
	line:SetSize(LIST_WIDTH - 44, LINE_HEIGHT)
	line.killed = line:CreateTexture(nil, "ARTWORK")
	line.killed:SetSize(12, 12)
	line.killed:SetPoint("LEFT", 2, 0)
	line.killed:SetTexture(KILLED_ICON)
	line.label = line:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	line.label:SetPoint("LEFT", 17, 0)
	line.label:SetJustifyH("LEFT")
	line.label:SetWordWrap(false)
	line.icons = line:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	line.icons:SetPoint("RIGHT", -4, 0)
	line.label:SetPoint("RIGHT", line.icons, "LEFT", -4, 0)
	line:SetHighlightTexture("Interface\\Buttons\\UI-Listbox-Highlight2", "ADD")
	line:SetScript("OnClick", function(self)
		Select(self.id)
	end)
	line:SetScript("OnEnter", function(self)
		if self.killed:IsShown() then
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetText(L.ENCOUNTER_KILLED)
			GameTooltip:Show()
		end
	end)
	line:SetScript("OnLeave", GameTooltip_Hide)
	return line
end

--- Returns [encounter ID] = true for each boss this character has killed since the last raid
-- reset.
local function KilledThisReset()
	local killed = {}
	local function Add(instance, difficulty)
		for _, zone in ipairs(Encounters.ZONES) do
			for _, encounter in ipairs(zone.instance == instance and zone.encounters or {}) do
				if C_RaidLocks.IsEncounterComplete(instance, encounter.id, difficulty) then
					killed[encounter.id] = true
				end
			end
		end
	end

	for index = 1, GetNumSavedInstances() do
		local _, _, _, difficulty, isLocked, _, _, _, _, _, _, _, _, instance = GetSavedInstanceInfo(index)
		if isLocked then
			Add(instance, difficulty)
		end
	end
	-- A lockout that began today may not be in the list of saved instances yet.
	local _, kind, difficulty, _, _, _, _, instance = GetInstanceInfo()
	if kind == "raid" then
		Add(instance, difficulty)
	end
	return killed
end

--- Sets the color and icon of a line. `killed` is true if the boss has been killed this reset.
local function MarkLine(line, killed)
	local isKilled = killed[line.id] or false
	local selected = Selected()
	line.killed:SetShown(isKilled)
	if selected and selected.id == line.id then
		line.label:SetTextColor(1, 0.82, 0)
	elseif isKilled then
		line.label:SetTextColor(0.5, 0.5, 0.5)
	else
		line.label:SetTextColor(1, 1, 1)
	end
end

--- Returns the instance ID of the player's current zone, or nil.
local function CurrentZone()
	local instance, name = select(8, GetInstanceInfo()), GetRealZoneText()
	for _, zone in ipairs(Encounters.ZONES) do
		if zone.instance == instance or zone.name == name then
			return zone
		end
	end
	return nil
end

--- Highlights the line that Enter selects and scrolls it into view.
local function Highlight(index)
	local popup = strip.popup
	local lines = popup.list.lines
	if popup.index and lines[popup.index] then
		lines[popup.index]:UnlockHighlight()
	end
	popup.index = index
	if not index then
		return
	end
	local line = lines[index]
	line:LockHighlight()

	local view = LIST_HEIGHT - 44 -- the height of the scroll frame, as set in CreatePopup
	local offset = popup.scroll:GetVerticalScroll()
	if line.top - LINE_HEIGHT < offset then
		offset = line.top - LINE_HEIGHT -- one line higher, to keep the zone heading visible
	elseif line.top + LINE_HEIGHT > offset + view then
		offset = line.top + LINE_HEIGHT - view
	end
	popup.scroll:UpdateScrollChildRect() -- the height of the list may just have changed
	popup.scroll:SetVerticalScroll(math.max(0, math.min(offset, popup.list.height - view)))
end

local function OnArrowPressed(_, key)
	local popup = strip.popup
	if popup.index and (key == "UP" or key == "DOWN") then
		Highlight(math.max(1, math.min(popup.count, popup.index + (key == "UP" and -1 or 1))))
	end
end

local function RefreshList()
	local popup = strip.popup
	local list = popup.list
	local text = popup.search:GetText() or ""
	local here = CurrentZone()
	local results = Encounters.Search(text, Widgets.TotemName, here and here.instance)
	local selected, killed = Selected(), KilledThisReset()
	local lines, headings, y = 0, 0, 0

	local function AddLine(id, label, icons)
		lines = lines + 1
		local line = list.lines[lines]
		if not line then
			line = NewLine(list)
			list.lines[lines] = line
		end
		line.id = id
		line.label:SetText(label)
		line.icons:SetText(icons)
		MarkLine(line, killed)
		line:SetPoint("TOPLEFT", 0, y)
		line.top = -y
		line:Show()
		y = y - LINE_HEIGHT
	end

	-- Returns the line to highlight first: the selected encounter unless it has been killed,
	-- otherwise the first encounter that hasn't been killed, otherwise the first line.
	local start, startsAlive
	if text == "" then
		AddLine(nil, L.ENCOUNTER_CLEAR, "")
	end
	for _, result in ipairs(results) do
		headings = headings + 1
		local heading = list.headings[headings]
		if not heading then
			heading = list:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
			list.headings[headings] = heading
		end
		heading:SetText(result.zone == here and L.ENCOUNTER_HERE:format(result.zone.name) or result.zone.name)
		heading:SetPoint("TOPLEFT", 4, y - 6)
		heading:Show()
		y = y - LINE_HEIGHT
		for _, encounter in ipairs(result.encounters) do
			local icons = {}
			for index, key in ipairs(Encounters.Counters(encounter)) do
				icons[index] = ("|T%s:14|t"):format(ns.Spells.Icon(key) or Widgets.EMPTY_ICON)
			end
			AddLine(encounter.id, encounter.name, table.concat(icons, " "))
			local isAlive = not killed[encounter.id]
			if not start or isAlive and (not startsAlive or text == "" and encounter == selected) then
				start, startsAlive = lines, isAlive
			end
		end
	end

	for index = lines + 1, #list.lines do
		list.lines[index]:Hide()
	end
	for index = headings + 1, #list.headings do
		list.headings[index]:Hide()
	end
	popup.empty:SetShown(#results == 0)
	list.height = math.max(1, -y)
	list:SetHeight(list.height)
	popup.count = lines
	Highlight(start)
end

local function CreatePopup()
	local popup = CreateFrame("Frame", nil, strip, "TooltipBackdropTemplate")
	popup:Hide()
	popup:SetFrameStrata("DIALOG")
	popup:SetSize(LIST_WIDTH, LIST_HEIGHT)
	popup:SetPoint("TOPLEFT", strip.picker, "BOTTOMLEFT", 0, -2)
	popup:EnableMouse(true)

	popup.search = CreateFrame("EditBox", nil, popup, "SearchBoxTemplate")
	popup.search:SetPoint("TOPLEFT", 16, -8)
	popup.search:SetSize(LIST_WIDTH - 30, 22)
	popup.search:SetAutoFocus(false)
	popup.search:HookScript("OnTextChanged", RefreshList)
	popup.search:SetScript("OnEnterPressed", function()
		if popup.index then
			Select(popup.list.lines[popup.index].id)
		end
	end)
	popup.search:SetAltArrowKeyMode(false) -- lets the arrow keys work without Alt
	popup.search:SetScript("OnArrowPressed", OnArrowPressed)
	popup.search:SetScript("OnEscapePressed", function()
		popup:Hide()
	end)

	local scroll = CreateFrame("ScrollFrame", nil, popup, "ScrollFrameTemplate")
	scroll:SetPoint("TOPLEFT", 8, -36)
	scroll:SetPoint("BOTTOMRIGHT", -26, 8)
	scroll.ScrollBar:SetHideIfUnscrollable(true)
	popup.scroll = scroll
	popup.list = CreateFrame("Frame", nil, scroll)
	popup.list:SetSize(LIST_WIDTH - 40, 1)
	popup.list.lines, popup.list.headings = {}, {}
	scroll:SetScrollChild(popup.list)

	popup.empty = popup:CreateFontString(nil, "ARTWORK", "GameFontDisable")
	popup.empty:SetPoint("CENTER")
	popup.empty:SetText(L.ENCOUNTER_NO_MATCH)

	popup:SetScript("OnShow", function(self)
		self:RegisterEvent("GLOBAL_MOUSE_DOWN")
		self:RegisterEvent("UPDATE_INSTANCE_INFO")
		RequestRaidInfo() -- the game answers with UPDATE_INSTANCE_INFO
		self.search:SetText("")
		self.search:SetFocus()
		RefreshList()
	end)
	popup:SetScript("OnHide", function(self)
		self:UnregisterEvent("GLOBAL_MOUSE_DOWN")
		self:UnregisterEvent("UPDATE_INSTANCE_INFO")
		self:Hide() -- also runs when the window is closed, so the list doesn't reappear with it
	end)
	popup:SetScript("OnEvent", function(self, event)
		if event == "UPDATE_INSTANCE_INFO" then
			local killed = KilledThisReset()
			for index = 1, self.count do -- update only the icons and colors; the highlighted line stays
				MarkLine(self.list.lines[index], killed)
			end
		elseif not self:IsMouseOver() and not strip.picker:IsMouseOver() then
			self:Hide() -- clicking outside the list closes it
		end
	end)
	return popup
end

-------------------------------------------------------------------------------
-- Encounter bar
-------------------------------------------------------------------------------

local function Refresh()
	local encounter = Selected()
	strip.picker:SetText(encounter and encounter.name or L.ENCOUNTER_PICK)
	RefreshChips(encounter)
end

function EncounterStrip.Create(parent, x, y, width)
	strip = CreateFrame("Frame", nil, parent)
	strip:SetPoint("TOPLEFT", x, y)
	strip:SetSize(width, STRIP_HEIGHT)
	strip.chips = {}
	strip.Refresh = Refresh

	strip.picker = CreateFrame("Button", nil, strip, "UIPanelButtonTemplate")
	strip.picker:SetSize(PICKER_WIDTH, 24)
	strip.picker:SetPoint("LEFT")
	strip.picker:SetScript("OnClick", function()
		strip.popup:SetShown(not strip.popup:IsShown())
	end)
	strip.popup = CreatePopup()
	return strip
end

-------------------------------------------------------------------------------
-- Automatic selection
-------------------------------------------------------------------------------

local function OnMouseover()
	local isChoosing = strip and strip.popup:IsVisible()
	if not InCombatLockdown() and not isChoosing then
		SelectUnit("mouseover")
	end
end

--- When the selected boss dies, selects the next one in the zone that is still alive.
local function OnEncounterEnd(_, id, _, _, _, success)
	if success ~= 1 or id ~= ns.Settings.account.encounter then
		return
	end
	local killed = KilledThisReset()
	local encounters = Encounters.byId[id].zone.encounters
	local position
	for index, encounter in ipairs(encounters) do
		if encounter.id == id then
			position = index
		end
	end
	for step = 1, #encounters - 1 do
		local candidate = encounters[(position + step - 1) % #encounters + 1]
		if not killed[candidate.id] then
			Select(candidate.id)
			return
		end
	end
end

--- Handles `event` only while `option` is on.
local function HandleWhile(option, event, handler)
	local function Update(isOn)
		(isOn and ns.Events.On or ns.Events.Off)(event, handler)
	end
	ns.Options.OnChange(option, Update)
	Update(ns.Options.Get(option))
end

--- Call at login.
function EncounterStrip.Start()
	HandleWhile("selectHovered", "UPDATE_MOUSEOVER_UNIT", OnMouseover)
	HandleWhile("selectNext", "ENCOUNTER_END", OnEncounterEnd)
end
