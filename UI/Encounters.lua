local _, ns = ...

--- The encounter bar above the Moot Board. The player selects an encounter, and the bar shows
-- which of its recommended totems are assigned. Clicking a totem assigns it. Without an encounter,
-- the bar shows the basic totems.
--
-- For a resistance totem, the leader and assistants can also mark a Paladin or Hunter as covering it; see
-- Sync/Covers.lua.
--
-- On some encounters an information icon follows the recommended totems. Its tooltip explains the
-- totems that only help if they are dropped at the right time.
--
-- The selection changes only when the player picks an encounter, or kills the selected boss with that
-- option on. Entering a zone doesn't change it. The addon can't recognize a boss that is targeted or
-- under the mouse, because the game hides the identity of creatures in raids.
--
-- If the "totemsByGroup" option is on, group-only totems are shown in the heading of each raid
-- group instead. The board calls RefreshGroup for each heading.
--
-- The selected encounter is not shared with the group.

local EncounterStrip = {}
ns.EncounterStrip = EncounterStrip

local L = ns.L
local Coverage, Covers, Encounters, Group = ns.Coverage, ns.Covers, ns.Encounters, ns.Group
local Gamepad, Roster, Totems, Widgets = ns.Gamepad, ns.Roster, ns.Totems, ns.Widgets

local PICKER_WIDTH, STRIP_HEIGHT = 216, 26
local ARROW_WIDTH, ARROW_GAP = 26, 4 -- the buttons on either side of the encounter's name
local CHIPS_LEFT = 2 * (ARROW_WIDTH + ARROW_GAP) + PICKER_WIDTH + 10
local CHIP_WIDTH, CHIP_GAP, SECTION_GAP = 44, 4, 18
local INFO_SIZE, INFO_GAP = 20, 10 -- the icon after the last recommended totem
local SHARED_GAP = 2 -- between totems of the same element in a group's heading
local LIST_WIDTH, LIST_HEIGHT, LINE_HEIGHT = 300, 330, 20

local STATE_ICON = {
	covered = "Interface\\RaidFrame\\ReadyCheck-Ready",
	partial = "Interface\\RaidFrame\\ReadyCheck-Waiting",
	missing = "Interface\\RaidFrame\\ReadyCheck-NotReady",
}
local NEUTRAL_COLOR = { 1, 1, 1, 0.08 }
local FLASH_TIME = 1.2 -- seconds
local GOOD = { 0.4, 0.9, 0.4 } -- tooltip text color
local AVOID_ICON = "Interface\\Buttons\\UI-GroupLoot-Pass-Up"

local strip
local exampleChoice -- the encounter ID selected in the example raid, or false for none; not saved

local function ShortName(name)
	return Roster.ShortName(Group.Shown().roster, name)
end

--- Returns the selected encounter, or nil.
local function Selected()
	local id = ns.Settings.account.encounter
	if Group.IsPreview() then
		if exampleChoice ~= nil then
			id = exampleChoice
		else
			id = id or ns.Preview.ENCOUNTER
		end
	end
	return id and Encounters.byId[id] or nil
end
EncounterStrip.Selected = Selected

--- Selects an encounter by its ID, or none if `id` is nil.
local function Select(id)
	if Group.IsPreview() then
		exampleChoice = id or false
	else
		ns.Settings.account.encounter = id
	end
	if strip then
		strip.popup:Hide()
	end
	Group.NotifyChanged() -- the board's warnings and headings depend on the encounter
end

--- Returns the recommendations to show in each raid group's heading. Empty if they are all shown
-- in the encounter bar.
function EncounterStrip.PerGroup()
	local list = {}
	if ns.Options.Get("totemsByGroup") and Group.Shown().roster.inRaid then
		for _, advice in ipairs(Encounters.Advice(Selected())) do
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

--- True if a chip's menu can include this shaman for the totem `key`. The player must be allowed to
-- assign it, and the shaman must be in the chip's raid group, if it has one. For a totem to avoid, only
-- shamans who have it assigned are included.
local function IsOffered(chip, shaman, key)
	local element = Totems.byKey[key].element
	return Group.CanAssign(shaman.name, element)
		and (not chip.group or shaman.group == chip.group)
		and (not chip.advice.avoid or Group.Shown().plan:Totem(shaman.name, element) == key)
end

--- Returns the Paladins or Hunters the player can mark as covering the chip's totem. There are none if the
-- player may not do this.
local function CoverCandidates(chip)
	local group = Group.Shown()
	if chip.advice.avoid or not Selected() or not Covers.CanSet(group) then
		return {}
	end
	return Covers.Candidates(group, chip.advice.keys[1])
end

local function CanClick(chip)
	if #CoverCandidates(chip) > 0 then
		return true
	end
	for _, shaman in ipairs(Group.Shown().roster.shamans) do
		for _, key in ipairs(chip.advice.keys) do
			if IsOffered(chip, shaman, key) then
				return true
			end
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
		if IsOffered(chip, shaman, key) and (chip.advice.avoid or not known or known[key]) then
			local current = group.plan:Totem(shaman.name, element)
			local isOwnChoice = group.plan:Choice(shaman.name, element) == ns.Assignments.OWN_CHOICE
			local replaces = isOwnChoice and L.OWN_CHOICE
				or current and current ~= key and Widgets.TotemName(current)
				or nil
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

--- Returns the names of spells as text, such as "Bloom, Wither".
local function SpellNames(ids)
	local names = {}
	for index, id in ipairs(ids) do
		names[index] = C_Spell.GetSpellName(id) or "?"
	end
	return table.concat(names, ", ")
end

--- Returns the name of the buff that covers a totem, such as "Fire Resistance Aura".
local function CoverName(key)
	return SpellNames({ Totems.byKey[key].coveredBy.spell })
end

--- Adds one menu entry for each Paladin or Hunter who can cover the totem.
local function AddCovers(root, chip)
	local candidates, encounter = CoverCandidates(chip), Selected()
	if #candidates == 0 or not encounter then
		return
	end
	local key = chip.advice.keys[1]
	root:CreateDivider()
	root:CreateTitle(L.COVER_TITLE:format(CoverName(key)))
	for _, member in ipairs(candidates) do
		local label = ShortName(member.name)
		if Group.Shown().roster.inRaid then
			label = L.ASSIGN_IN_GROUP:format(label, member.group)
		end
		for other, holder in pairs(Covers.Find(Group.Shown(), encounter)) do
			if holder.name == member.name and other ~= key then
				label = L.ASSIGN_REPLACES:format(label, CoverName(other))
			end
		end
		local function IsMarked()
			local cover = Covers.Find(Group.Shown(), encounter)[key]
			return cover ~= nil and cover.name == member.name
		end
		root:CreateCheckbox(label, IsMarked, function()
			Covers.Set(encounter, key, not IsMarked() and member.name or nil)
		end)
	end
end

local function OpenAssignMenu(chip)
	ns.Menus.Open(chip, function(root)
		for _, key in ipairs(chip.advice.keys) do
			root:CreateTitle((chip.advice.avoid and L.ASSIGN_REMOVE or L.ASSIGN_TITLE):format(Widgets.TotemName(key)))
			AddShamans(root, chip, key)
		end
		AddCovers(root, chip)
	end)
end

--- Returns the reason for a recommendation, such as "Removes Bloom".
local function Reason(advice)
	if not advice.spells then
		return L.COUNTER_always
	end
	local text = advice.avoid and L.COUNTER_avoid
		or Encounters.IsPerGroup(advice) and L.COUNTER_removes
		or L.COUNTER_reduces
	return text:format(SpellNames(advice.spells))
end

--- Returns the background color of a chip. Only problems have a color. A missing basic totem has high
-- severity. A missing counter has medium severity, also if only some raid groups lack it, and so does
-- an assigned totem that should be avoided. A missing Mana Spring has no color, because it is neither
-- a basic totem nor a counter.
local function ChipColor(advice, state)
	local colors = ns.Colors.Get().problem
	if advice.avoid then
		return state == "missing" and NEUTRAL_COLOR or colors.medium
	elseif state == "covered" then
		return NEUTRAL_COLOR
	elseif advice.isEssential then
		return colors.high
	end
	return advice.spells and colors.medium or NEUTRAL_COLOR
end

local function BuildChipTooltip(chip)
	local advice, coverage = chip.advice, chip.coverage
	local bad = ns.Colors.Get().text[advice.isEssential and "high" or "medium"]
	local names = {}
	for index, key in ipairs(advice.keys) do
		names[index] = Widgets.TotemName(key)
	end
	GameTooltip:SetText(table.concat(names, L.OR), 1, 1, 1)
	GameTooltip:AddLine(Reason(advice), 1, 0.82, 0, true)

	-- A totem to avoid is in order when nobody has it assigned.
	if coverage.state == "missing" then
		local text = chip.group and L.COVERAGE_group:format(chip.group) or L.COVERAGE_missing
		GameTooltip:AddLine(text, unpack(advice.avoid and GOOD or bad))
	end
	local red, green, blue = unpack(advice.avoid and bad or GOOD)
	if coverage.cover then
		local name, buff = ShortName(coverage.cover.name), CoverName(advice.keys[1])
		GameTooltip:AddDoubleLine(name, buff, red, green, blue, 0.8, 0.8, 0.8)
	end
	for _, entry in ipairs(coverage.by) do
		GameTooltip:AddDoubleLine(
			ShortName(entry.shaman.name),
			L.GROUP:format(entry.shaman.group),
			red,
			green,
			blue,
			0.8,
			0.8,
			0.8
		)
	end
	if coverage.state == "partial" and not advice.avoid then
		local badRed, badGreen, badBlue = unpack(bad)
		GameTooltip:AddLine(
			L.COVERAGE_partial:format(Widgets.GroupList(coverage.open)),
			badRed,
			badGreen,
			badBlue,
			true
		)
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
	chip.mark = chip:CreateTexture(nil, "ARTWORK")
	chip.mark:SetSize(15, 15)

	-- Shown for a moment when the totem has been assigned or unassigned.
	chip.glow = chip:CreateTexture(nil, "BORDER")
	chip.glow:SetAllPoints()
	chip.glow:SetAlpha(0)
	chip.flash = chip.glow:CreateAnimationGroup()
	local fade = chip.flash:CreateAnimation("Alpha")
	fade:SetFromAlpha(0.7)
	fade:SetToAlpha(0)
	fade:SetDuration(FLASH_TIME)
	chip:SetScript("OnHide", function(self)
		self.flash:Stop()
		self.shows = nil -- changes made while the chip is hidden don't make it flash
	end)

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

--- Makes a chip flash if the number of players who provide its effect has changed since the last update:
-- in one color if it went up, unless the totem was already covered, and in another if it went down,
-- unless the totem is still covered.
local function FlashIfChanged(chip)
	local encounter, coverage = Selected(), chip.coverage
	local shows = ("%s;%s;%s;%s"):format(
		encounter and encounter.id or 0,
		tostring(chip.group),
		tostring(Group.IsPreview()),
		chip.advice.keys[1]
	)
	local count, isCovered = #coverage.by + (coverage.cover and 1 or 0), coverage.state == "covered"
	if chip.shows == shows and not chip.advice.avoid then
		local colors = ns.Colors.Get()
		local color = count > chip.count and not chip.wasCovered and colors.assigned
			or count < chip.count and not isCovered and colors.unassigned
		if color then
			chip.glow:SetColorTexture(unpack(color))
			chip.flash:Stop()
			chip.flash:Play()
		end
	end
	chip.shows, chip.wasCovered, chip.count = shows, isCovered, count
end

--- Updates a chip. `group` is the raid group it stands for, or nil for the whole raid. The totem's
-- name is shown if `hasLabel` is true.
local function RefreshChip(chip, advice, group, hasLabel)
	local shown = Group.Shown()
	chip.advice, chip.group = advice, group
	local covers = not advice.avoid and Covers.Find(shown, Selected()) or nil
	chip.coverage = Coverage.Check(advice.keys, shown.roster, shown.plan, shown.known, covers)
	if group then
		chip.coverage = Coverage.InGroup(chip.coverage, group)
	end
	local state = chip.coverage.state
	-- Of several alternatives, show the one that is assigned.
	local assigned = chip.coverage.by[1]
	local key = assigned and assigned.key or advice.keys[1]

	local icon = ns.Spells.Icon(key)
	if chip.coverage.cover and not assigned then
		icon = C_Spell.GetSpellTexture(Totems.byKey[key].coveredBy.spell)
	end
	chip.icon:SetTexture(icon or Widgets.EMPTY_ICON)
	chip.icon:SetDesaturated(state == "missing")
	chip.label:SetText(hasLabel and Widgets.TotemName(key) or "")
	chip.mark:SetTexture(advice.avoid and AVOID_ICON or STATE_ICON[state])
	chip.background:SetColorTexture(unpack(ChipColor(advice, state)))
	chip:Show()
	FlashIfChanged(chip)
end

local function GetChip(parent, index)
	parent.chips[index] = parent.chips[index] or NewChip(parent)
	return parent.chips[index]
end

local function PlaceChip(chip, x, width, height)
	local margin = width < CHIP_WIDTH and 1 or 3 -- three chips in one column are only just wide enough
	chip:SetSize(width, height)
	chip:SetPoint("LEFT", x, 0)
	chip.icon:SetPoint("LEFT", margin, 0)
	chip.mark:SetPoint("RIGHT", -margin, 0)
end

local function HideChipsAfter(parent, count)
	for index = count + 1, #parent.chips do
		parent.chips[index]:Hide()
	end
end

local function RefreshChips(encounter)
	local perGroup = #EncounterStrip.PerGroup() > 0
	local count, x, previous = 0, CHIPS_LEFT, nil
	local roster = Group.Shown().roster
	local isEmpty = not encounter and not roster.inRaid and #roster.shamans == 0
	for _, advice in ipairs(isEmpty and {} or Encounters.Advice(encounter)) do
		if not (perGroup and Encounters.IsPerGroup(advice)) then
			count = count + 1
			-- Leave a gap between the general recommendations, the counters and the totems to
			-- avoid.
			if previous and (not previous.spells ~= not advice.spells or not previous.avoid ~= not advice.avoid) then
				x = x + SECTION_GAP
			end
			previous = advice
			local chip = GetChip(strip, count)
			PlaceChip(chip, x, CHIP_WIDTH, STRIP_HEIGHT)
			RefreshChip(chip, advice)
			x = x + CHIP_WIDTH + CHIP_GAP
		end
	end
	HideChipsAfter(strip, count)
	strip.info:SetPoint("LEFT", x - CHIP_GAP + INFO_GAP, 0)
	strip.info.totems = encounter and encounter.situational
	strip.info:SetShown(strip.info.totems ~= nil)
end

--- Fills the tooltip of the information icon.
local function BuildInfoTooltip(info)
	GameTooltip:SetText(L.SITUATIONAL_TITLE, 1, 1, 1)
	for _, entry in ipairs(info.totems) do
		local what = entry.slows or SpellNames(entry.spells)
		GameTooltip:AddLine(Widgets.TotemLabel(entry.key), 1, 0.82, 0)
		GameTooltip:AddLine(L["SITUATIONAL_" .. entry.key]:format(what), 1, 1, 1, true)
	end
end

local function NewInfoIcon()
	local info = CreateFrame("Button", nil, strip)
	info:SetSize(INFO_SIZE, INFO_SIZE)
	info:SetNormalTexture("Interface\\FriendsFrame\\InformationIcon")
	info:SetHighlightTexture("Interface\\FriendsFrame\\InformationIcon-Highlight", "ADD")
	Widgets.SetTooltip(info, BuildInfoTooltip)
	return info
end

--- Shows the group-only totems in a raid group's heading, each above the column of its element.
-- `heading` is a frame with a `chips` table. The columns start at `left`. Totems of the same element
-- share a column and are shown without their names.
function EncounterStrip.RefreshGroup(heading, group, list, left, columnWidth)
	local byElement = {}
	for _, advice in ipairs(list) do
		local element = Totems.byKey[advice.keys[1]].element
		byElement[element] = byElement[element] or {}
		table.insert(byElement[element], advice)
	end

	local count = 0
	for column, element in ipairs(Totems.ELEMENTS) do
		local sharing = byElement[element] or {}
		local width = math.floor((columnWidth - CHIP_GAP - (#sharing - 1) * SHARED_GAP) / math.max(#sharing, 1))
		for index, advice in ipairs(sharing) do
			count = count + 1
			local chip = GetChip(heading, count)
			local x = left + (column - 1) * columnWidth + (index - 1) * (width + SHARED_GAP)
			PlaceChip(chip, x, width, STRIP_HEIGHT - 4)
			RefreshChip(chip, advice, group, #sharing == 1)
		end
	end
	HideChipsAfter(heading, count)
end

-------------------------------------------------------------------------------
-- Encounter list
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
	line.strike = line:CreateTexture(nil, "OVERLAY") -- drawn through the name of a boss that was killed
	line.strike:SetHeight(1)
	line.strike:SetPoint("LEFT", line.label, -1, 0)
	line:SetHighlightTexture("Interface\\Buttons\\UI-Listbox-Highlight2", "ADD")
	line:SetScript("OnClick", function(self)
		Select(self.id)
	end)
	line:SetScript("OnEnter", function(self)
		if self.strike:IsShown() then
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

--- Sets the color of a line and crosses out a boss that has been killed this reset. `killed` is the
-- result of KilledThisReset.
local function MarkLine(line, killed)
	local isKilled = killed[line.id] or false
	local selected = Selected()
	local red, green, blue = 1, 1, 1
	if (selected and selected.id) == line.id then
		red, green, blue = 1, 0.82, 0
	elseif isKilled then
		red, green, blue = 0.5, 0.5, 0.5
	end
	line.label:SetTextColor(red, green, blue)
	line.strike:SetColorTexture(red, green, blue)
	line.strike:SetWidth(line.label:GetStringWidth() + 2)
	line.strike:SetShown(isKilled)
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
	local popup
	local function Close()
		popup:Hide()
	end
	local host = Gamepad.NewHost(true, Close)
	strip:HookScript("OnHide", Close)
	popup = CreateFrame("Frame", nil, host, "TooltipBackdropTemplate")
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
	popup.search:SetScript("OnEscapePressed", Close)

	local scroll = CreateFrame("ScrollFrame", nil, popup, "ScrollFrameTemplate")
	scroll:SetPoint("TOPLEFT", 8, -36)
	scroll:SetPoint("BOTTOMRIGHT", -26, 8)
	scroll.ScrollBar:SetHideIfUnscrollable(true)
	Gamepad.Skip(scroll.ScrollBar)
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
		if not Gamepad.IsOn() then
			self.search:SetFocus()
		end
		RefreshList()
		Widgets.MatchScale(self, strip)
		Gamepad.Focus(host, self.list.lines[self.index])
	end)
	popup:SetScript("OnHide", function(self)
		self:UnregisterEvent("GLOBAL_MOUSE_DOWN")
		self:UnregisterEvent("UPDATE_INSTANCE_INFO")
		self:Hide() -- also runs when the whole interface is hidden, so that the list doesn't reappear with it
		Gamepad.Release(host)
	end)
	popup:SetScript("OnEvent", function(self, event)
		if event == "UPDATE_INSTANCE_INFO" then
			local killed = KilledThisReset()
			for index = 1, self.count do -- update only the marks and colors; the highlighted line stays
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

--- Updates the arrow buttons. They go through the entries of the encounter list in the same order,
-- starting with no encounter.
local function RefreshArrows()
	local here, selected = CurrentZone(), Selected()
	local ids, position = { false }, 1 -- false stands for no encounter
	for _, zone in ipairs(Encounters.ZonesFrom(here and here.instance)) do
		for _, encounter in ipairs(zone.encounters) do
			ids[#ids + 1] = encounter.id
			if encounter == selected then
				position = #ids
			end
		end
	end
	strip.back.id, strip.forward.id = ids[position - 1], ids[position + 1]
	strip.back:SetEnabled(strip.back.id ~= nil)
	strip.forward:SetEnabled(strip.forward.id ~= nil)
end

local function Refresh()
	local encounter = Selected()
	strip.picker:SetText(encounter and encounter.name or L.ENCOUNTER_PICK)
	RefreshArrows()
	RefreshChips(encounter)
end

--- Creates an arrow button from one of the templates that the game's dropdowns use.
local function NewArrow(template)
	local arrow = CreateFrame("Button", nil, strip, template)
	arrow:SetScript("OnClick", function(self)
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		Select(self.id or nil)
	end)
	return arrow
end

--- Returns the bar's buttons from left to right, for the D-pad.
function EncounterStrip.GetLine()
	local line = { strip.back, strip.picker, strip.forward, unpack(strip.chips) }
	line[#line + 1] = strip.info
	return line
end

function EncounterStrip.Create(parent, x, y, width)
	strip = CreateFrame("Frame", nil, parent)
	strip:SetPoint("TOPLEFT", x, y)
	strip:SetSize(width, STRIP_HEIGHT)
	strip.chips = {}
	strip.Refresh = Refresh

	strip.picker = CreateFrame("Button", nil, strip, "UIPanelButtonTemplate")
	strip.picker:SetSize(PICKER_WIDTH, 24)
	strip.picker:SetPoint("LEFT", ARROW_WIDTH + ARROW_GAP, 0)
	strip.picker:SetScript("OnClick", function()
		strip.popup:SetShown(not strip.popup:IsShown())
	end)
	strip.popup = CreatePopup()
	strip.info = NewInfoIcon()

	strip.back = NewArrow("SteppersDecrementButtonTemplate")
	strip.back:SetPoint("RIGHT", strip.picker, "LEFT", -ARROW_GAP, 0)
	strip.forward = NewArrow("SteppersIncrementButtonTemplate")
	strip.forward:SetPoint("LEFT", strip.picker, "RIGHT", ARROW_GAP, 0)
	strip:RegisterEvent("PLAYER_ENTERING_WORLD") -- the list starts with the current zone
	strip:SetScript("OnEvent", RefreshArrows)
	return strip
end

-------------------------------------------------------------------------------
-- Automatic selection
-------------------------------------------------------------------------------

--- When the selected boss dies, selects the next one in the zone that is still alive.
local function OnEncounterEnd(_, id, _, _, _, success)
	if success ~= 1 or Group.IsPreview() or id ~= ns.Settings.account.encounter then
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

--- Call at login.
function EncounterStrip.Start()
	local function Update(isOn)
		(isOn and ns.Events.On or ns.Events.Off)("ENCOUNTER_END", OnEncounterEnd)
	end
	ns.Options.OnChange("selectNext", Update)
	Update(ns.Options.Get("selectNext"))
end
