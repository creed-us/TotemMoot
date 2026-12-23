local _, ns = ...

--- The strip above the raid board: pick an encounter, see which of its recommended totems
-- are assigned, and click one to assign it.
--
-- With the "totemsByGroup" option, totems that only reach the shaman's own group are shown in
-- the heading of each raid group instead. The board calls RefreshGroup for those.
--
-- The choice of encounter is only for the player's own view. It isn't shared.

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
-- A missing counter stands out. The rest are quieter.
local COUNTER_COLOR = {
	covered = { 0.2, 0.7, 0.2, 0.3 },
	partial = { 1, 0.7, 0.1, 0.3 },
	missing = { 0.9, 0.15, 0.1, 0.45 },
}
local ALWAYS_COLOR = { 1, 1, 1, 0.08 }
local GOOD, BAD = { 0.4, 0.9, 0.4 }, { 1, 0.3, 0.2 } -- tooltip text
local AVOID_ICON = "Interface\\Buttons\\UI-GroupLoot-Pass-Up"

local strip

local function ShortName(name)
	return Roster.ShortName(Group.Shown().roster, name)
end

--- The chosen encounter, or nil.
local function Selected()
	local id = ns.Settings.account.encounter or (Group.IsPreview() and ns.Preview.ENCOUNTER)
	return id and Encounters.byId[id]
end
EncounterStrip.Selected = Selected

local function Select(id)
	ns.Settings.account.encounter = id
	strip.popup:Hide()
	Group.NotifyChanged() -- the rows below depend on it too
end

--- Picks the encounter of the boss we have targeted, if we lead the group. The board calls
-- this when it opens, so it never changes under someone who is already using it.
function EncounterStrip.SelectTarget()
	local roster = Group.Shown().roster
	if Group.IsPreview() or not roster.inGroup or not Roster.IsLeading(roster, roster.me) then
		return
	end
	local guid = UnitGUID("target")
	if issecretvalue(guid) or not guid or UnitIsDead("target") then
		return -- the game hides who a unit is at times, such as during a fight
	end
	local kind, _, _, _, _, npc = strsplit("-", guid)
	local encounter = (kind == "Creature" or kind == "Vehicle") and Encounters.byNPC[tonumber(npc)]
	if encounter and encounter ~= Selected() then
		Select(encounter.id)
	end
end

--- Advice to show beside each raid group: an array, empty when it all goes in the strip.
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

--- Whether a chip's menu could offer this shaman: one we may edit, in the chip's raid group
-- if it has one. A totem to avoid can only be taken away.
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

--- One line per shaman, saying what they would give up. Those with nothing assigned for the
-- element come first.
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

--- "Removes Bloom", or whatever this totem does here.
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

	-- For a totem to avoid, nobody having it is the good news.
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

--- Fills in a chip. `group` is the raid group it stands for, or nil for the whole raid.
local function RefreshChip(chip, advice, group)
	local shown = Group.Shown()
	chip.advice, chip.group = advice, group
	chip.coverage = Coverage.Check(advice.keys, shown.roster, shown.plan, shown.known)
	if group then
		chip.coverage = Coverage.InGroup(chip.coverage, group)
	end
	local state = chip.coverage.state
	-- With alternatives, show the one that was chosen.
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
			-- A gap between what is always good, what this boss calls for, and what to avoid.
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

--- Puts the group-only totems in a raid group's heading, a frame with a `chips` table.
-- They share the space from `left` over `width`.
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
-- The list to pick from
-------------------------------------------------------------------------------

local function NewLine(parent)
	local line = CreateFrame("Button", nil, parent)
	line:SetSize(LIST_WIDTH - 44, LINE_HEIGHT)
	line.label = line:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	line.label:SetPoint("LEFT", 12, 0)
	line.label:SetJustifyH("LEFT")
	line.label:SetWordWrap(false)
	line.icons = line:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	line.icons:SetPoint("RIGHT", -4, 0)
	line.label:SetPoint("RIGHT", line.icons, "LEFT", -4, 0)
	line:SetHighlightTexture("Interface\\Buttons\\UI-Listbox-Highlight2", "ADD")
	line:SetScript("OnClick", function(self)
		Select(self.id)
	end)
	return line
end

--- The zone the player is in, or nil.
local function CurrentZone()
	local instance, name = select(8, GetInstanceInfo()), GetRealZoneText()
	for _, zone in ipairs(Encounters.ZONES) do
		if zone.instance == instance or zone.name == name then
			return zone
		end
	end
	return nil
end

--- Marks the line that Enter picks, and scrolls it into view.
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

	local view = LIST_HEIGHT - 44 -- the space inside the scroll frame, as placed in CreatePopup
	local offset = popup.scroll:GetVerticalScroll()
	if line.top - LINE_HEIGHT < offset then
		offset = line.top - LINE_HEIGHT -- one more, to show the zone above it
	elseif line.top + LINE_HEIGHT > offset + view then
		offset = line.top + LINE_HEIGHT - view
	end
	popup.scroll:UpdateScrollChildRect() -- the list may have just changed height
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
	local selected = Selected()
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
		if selected and selected.id == id then
			line.label:SetTextColor(1, 0.82, 0)
		else
			line.label:SetTextColor(1, 1, 1)
		end
		line:SetPoint("TOPLEFT", 0, y)
		line.top = -y
		line:Show()
		y = y - LINE_HEIGHT
	end

	local start -- the line to begin at: the chosen encounter, or else the first one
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
			if not start or text == "" and encounter == selected then
				start = lines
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
	popup.search:SetAltArrowKeyMode(false) -- plain arrow keys, without Alt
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
		self.search:SetText("")
		self.search:SetFocus()
		RefreshList()
	end)
	popup:SetScript("OnHide", function(self)
		self:UnregisterEvent("GLOBAL_MOUSE_DOWN")
		self:Hide() -- also when only the window was closed, so it doesn't come back with it
	end)
	popup:SetScript("OnEvent", function(self) -- a click anywhere else closes it
		if not self:IsMouseOver() and not strip.picker:IsMouseOver() then
			self:Hide()
		end
	end)
	return popup
end

-------------------------------------------------------------------------------
-- Strip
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
