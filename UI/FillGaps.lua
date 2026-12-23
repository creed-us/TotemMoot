local _, ns = ...

--- The Fill gaps button and the panel with its suggested changes. Changes are made only when the
-- player clicks Accept.

local FillGaps = {}
ns.FillGaps = FillGaps

local L = ns.L
local EncounterStrip, Group, Widgets = ns.EncounterStrip, ns.Group, ns.Widgets

local WIDTH, HEIGHT, LINE_HEIGHT = 480, 320, 20
local NAME_WIDTH = 150
local RECHECK_DELAY = 1 -- seconds for which Accept is disabled after the suggestions change by themselves

local button, popup

--- Returns the suggested changes, the needs that can't be met, and a string that identifies this
-- combination. The string is used to detect when the suggestions change.
local function Suggest()
	local group = Group.Shown()
	local encounter = EncounterStrip.Selected()
	local changes, unmet = ns.Suggest.Fill(encounter, group.roster, group.plan, group.known,
		Group.CanEdit, function(name)
			return (Group.IgnoresAssignments(name, group.roster.me))
		end)
	local parts = { encounter.id, tostring(Group.IsPreview()) }
	for _, change in ipairs(changes) do
		parts[#parts + 1] = ("%s:%s:%s:%s"):format(
			change.shaman.name, change.element, change.from or "", change.to or "")
	end
	for _, need in ipairs(unmet) do
		parts[#parts + 1] = need.key .. (need.group or "")
	end
	return changes, unmet, table.concat(parts, ";")
end

--- Lists unmet needs with one entry per totem, such as "Tremor, group 2, 4".
local function UnmetTexts(unmet, inRaid)
	local texts, groups = {}, {}
	for _, need in ipairs(unmet) do
		if not groups[need.key] then
			groups[need.key] = {}
			texts[#texts + 1] = need.key
		end
		table.insert(groups[need.key], need.group)
	end
	for index, key in ipairs(texts) do
		local name = Widgets.TotemName(key)
		table.sort(groups[key])
		texts[index] = inRaid and #groups[key] > 0
			and L.FILL_IN_GROUPS:format(name, table.concat(groups[key], ", ")) or name
	end
	return texts
end

local function ChangeText(change)
	local key = change.to or change.from
	local text = ("|T%s:16|t %s"):format(ns.Spells.Icon(key) or Widgets.EMPTY_ICON, Widgets.TotemName(key))
	if not change.to then
		return L.FILL_REMOVE:format(text)
	elseif change.from then
		return L.ASSIGN_REPLACES:format(text, Widgets.TotemName(change.from))
	end
	return text
end

local function NewLine(parent)
	local line = CreateFrame("Frame", nil, parent)
	line:SetSize(WIDTH - 50, LINE_HEIGHT)
	line.name = line:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
	line.name:SetPoint("LEFT", 4, 0)
	line.text = line:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	for _, part in ipairs({ line.name, line.text }) do
		part:SetJustifyH("LEFT")
		part:SetWordWrap(false)
	end
	return line
end

local function Draw(changes, unmet)
	local roster = Group.Shown().roster
	local list, count = popup.list, 0

	local function AddLine(name, text)
		count = count + 1
		local line = list.lines[count] or NewLine(list)
		list.lines[count] = line
		line:SetPoint("TOPLEFT", 0, -(count - 1) * LINE_HEIGHT)
		line.name:SetText(name)
		line.name:SetWidth(text and NAME_WIDTH or WIDTH - 60)
		line.text:SetPoint("LEFT", NAME_WIDTH + 8, 0)
		line.text:SetPoint("RIGHT", -4, 0)
		line.text:SetText(text or "")
		line:Show()
	end

	local previous
	for _, change in ipairs(changes) do
		local name = ns.Roster.ShortName(roster, change.shaman.name)
		if roster.inRaid then
			name = L.ASSIGN_IN_GROUP:format(name, change.shaman.group)
		end
		AddLine(previous ~= change.shaman and name or "", ChangeText(change))
		previous = change.shaman
	end
	if #changes == 0 then
		AddLine(L.FILL_NOTHING)
	end
	if #unmet > 0 then
		AddLine("")
		AddLine(L.FILL_UNMET)
		for _, text in ipairs(UnmetTexts(unmet, roster.inRaid)) do
			AddLine("", text)
		end
	end
	for index = count + 1, #list.lines do
		list.lines[index]:Hide()
	end
	list:SetHeight(math.max(1, count * LINE_HEIGHT))
end

--- Updates the panel if the suggestions are different from the ones shown.
local function RefreshPopup(changes, unmet, summary)
	if summary == popup.summary then
		return
	end
	local isNew = popup.summary == nil
	popup.summary, popup.changes = summary, changes
	popup.title:SetText(L.FILL_TITLE:format(EncounterStrip.Selected().name))
	Draw(changes, unmet)
	popup.accept:SetEnabled(isNew and #changes > 0)
	if not isNew then
		-- The suggestions changed while the panel was open. Disable Accept briefly so that the
		-- player doesn't accept something they haven't seen.
		C_Timer.After(RECHECK_DELAY, function()
			if popup.summary == summary then
				popup.accept:SetEnabled(#changes > 0)
			end
		end)
	end
end

local function Accept()
	local edits = {}
	for index, change in ipairs(popup.changes) do
		edits[index] = { name = change.shaman.name, element = change.element, key = change.to }
	end
	popup:Hide()
	Group.EditAll(edits)
end

local function CreatePopup(parent)
	popup = Widgets.NewPopup(parent, WIDTH, HEIGHT, Accept, function(self)
		self.summary = nil
	end)
	local scroll = CreateFrame("ScrollFrame", nil, popup, "ScrollFrameTemplate")
	scroll:SetPoint("TOPLEFT", 10, -36)
	scroll:SetPoint("BOTTOMRIGHT", -28, 40)
	scroll.ScrollBar:SetHideIfUnscrollable(true)
	popup.list = CreateFrame("Frame", nil, scroll)
	popup.list:SetSize(WIDTH - 40, 1)
	popup.list.lines = {}
	scroll:SetScrollChild(popup.list)
	return popup
end

--- Updates the button and the panel. Called each time the board is redrawn.
function FillGaps.Refresh()
	local canFill = false
	if EncounterStrip.Selected() then
		for _, shaman in ipairs(Group.Shown().roster.shamans) do
			canFill = canFill or Group.CanEdit(shaman.name)
		end
	end
	local changes, unmet, summary
	button.isComplete = false
	if canFill then
		changes, unmet, summary = Suggest()
		button.isComplete = #changes == 0 and #unmet == 0
	end
	canFill = canFill and not button.isComplete
	button:SetEnabled(canFill)
	if not canFill then
		popup:Hide()
	elseif popup:IsShown() then
		RefreshPopup(changes, unmet, summary)
	end
end

--- Creates the button and returns it. The board positions it.
function FillGaps.Create(parent)
	popup = CreatePopup(parent)
	button = Widgets.NewButton(parent, 90, L.FILL_BUTTON, function()
		if popup:IsShown() then
			popup:Hide()
		else
			popup.summary = nil
			RefreshPopup(Suggest())
			popup:Show()
		end
	end)
	button.popup = popup
	button:SetMotionScriptsWhileDisabled(true)
	Widgets.SetTooltip(button, function()
		GameTooltip:SetText(L.FILL_BUTTON, 1, 1, 1)
		GameTooltip:AddLine(not EncounterStrip.Selected() and L.FILL_TIP_PICK
			or button.isComplete and L.FILL_COMPLETE or L.FILL_TIP, 1, 0.82, 0, true)
	end)
	return button
end
