local _, ns = ...

--- The Auto Fill button and the panel with its suggested changes. Changes are made only when the
-- player clicks Accept. Locked slots and shamans who don't follow the player's assignments are left out.
-- The player can still assign totems to those shamans on the board.

local AutoFill = {}
ns.AutoFill = AutoFill

local L = ns.L
local EncounterStrip, Group, Options, Widgets = ns.EncounterStrip, ns.Group, ns.Options, ns.Widgets

local WIDTH, HEIGHT, LINE_HEIGHT = 480, 320, 20
local NAME_WIDTH = 150
local LABEL_WIDTH = 120 -- of the checkbox at the bottom
local RECHECK_DELAY = 1 -- seconds for which Accept is disabled after the suggestions change by themselves

local button, popup

--- Returns { changes, unmet, leftOut, summary }. If `essentialsOnly` is true, only the basic totems are
-- filled.
--   changes  the suggested changes
--   unmet    the needs that can't be met
--   leftOut  the names of the shamans who were left out
--   summary  a string that identifies this combination, to detect when the suggestions change
local function Suggest(essentialsOnly)
	local group = Group.Shown()
	local encounter = EncounterStrip.Selected()
	local function IsLeftOut(name)
		return Group.CanEdit(name) and Group.IgnoresAssignments(name, group.roster.me)
	end
	local changes, unmet = ns.Suggest.Fill(encounter, group.roster, group.plan, group.known, function(name, element)
		return Group.CanAssign(name, element) and not IsLeftOut(name)
	end, essentialsOnly, ns.Covers.Find(group, encounter))

	local leftOut = {}
	for _, shaman in ipairs(group.roster.shamans) do
		if shaman.online and IsLeftOut(shaman.name) then
			leftOut[#leftOut + 1] = shaman.name
		end
	end
	local parts = { encounter and encounter.id or 0, tostring(Group.IsPreview()) }
	for _, change in ipairs(changes) do
		parts[#parts + 1] = ("%s:%s:%s:%s"):format(
			change.shaman.name,
			change.element,
			change.from or "",
			change.to or ""
		)
	end
	for _, need in ipairs(unmet) do
		parts[#parts + 1] = need.key .. (need.group or "")
	end
	parts[#parts + 1] = table.concat(leftOut, ",")
	return { changes = changes, unmet = unmet, leftOut = leftOut, summary = table.concat(parts, ";") }
end

--- Lists unmet needs with one entry per totem, such as "Tremor: groups 2, 4".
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
		texts[index] = inRaid and #groups[key] > 0 and L.FILL_IN_GROUPS:format(name, Widgets.GroupList(groups[key]))
			or name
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

local function Draw(suggestions)
	local changes, unmet = suggestions.changes, suggestions.unmet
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
		-- The panel closes when everything recommended is covered, so with no unmet needs only the basic
		-- totems were checked.
		AddLine(#unmet == 0 and L.FILL_BASIC_COMPLETE or L.FILL_NOTHING)
	end
	if #unmet > 0 then
		AddLine("")
		AddLine(L.FILL_UNMET)
		for _, text in ipairs(UnmetTexts(unmet, roster.inRaid)) do
			AddLine("", text)
		end
		if #suggestions.leftOut > 0 then
			AddLine("")
			AddLine(L.FILL_LEFT_OUT)
			for _, name in ipairs(suggestions.leftOut) do
				AddLine("", ns.Roster.ShortName(roster, name))
			end
		end
	end
	for index = count + 1, #list.lines do
		list.lines[index]:Hide()
	end
	list:SetHeight(math.max(1, count * LINE_HEIGHT))
end

--- Updates the panel if the suggestions are different from the ones shown.
local function RefreshPopup(suggestions)
	local summary, changes = suggestions.summary, suggestions.changes
	if summary == popup.summary then
		return
	end
	local isNew = popup.summary == nil
	popup.summary, popup.changes = summary, changes
	local encounter = EncounterStrip.Selected()
	popup.title:SetText(encounter and L.FILL_TITLE:format(encounter.name) or L.FILL_TITLE_BASIC)
	-- Without an encounter there is nothing to fill but the basic totems.
	popup.recommended:SetEnabled(encounter ~= nil)
	popup.recommended.label:SetAlpha(encounter and 1 or 0.5)
	Draw(suggestions)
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

--- Fills the panel when it opens or when the player switches Fill Recommended.
local function StartPopup()
	local fillRecommended = Options.Get("fillRecommended")
	popup.recommended:SetChecked(fillRecommended)
	popup.summary = nil
	RefreshPopup(Suggest(not fillRecommended))
end

local function Accept()
	local edits = {}
	for index, change in ipairs(popup.changes) do
		edits[index] = { name = change.shaman.name, element = change.element, key = change.to }
	end
	popup:Hide()
	Group.EditAll(edits, L.FILL_BUTTON)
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

	local recommended = Widgets.NewCheckbox(popup, 0, 0, function(checked)
		Options.Set("fillRecommended", checked and true or false)
	end)
	recommended:ClearAllPoints()
	recommended:SetPoint("BOTTOMLEFT", 10, 10)
	recommended.label = recommended:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	recommended.label:SetPoint("LEFT", recommended, "RIGHT", 2, 0)
	recommended.label:SetText(L.OPTION_fillRecommended)
	recommended:SetHitRectInsets(0, -LABEL_WIDTH, 0, 0) -- the label can be clicked too
	Widgets.SetTooltip(recommended, function()
		GameTooltip:SetText(L.OPTION_fillRecommended, 1, 1, 1)
		GameTooltip:AddLine(L.TIP_OPTION_fillRecommended, 1, 0.82, 0, true)
		if not EncounterStrip.Selected() then
			GameTooltip:AddLine(L.FILL_TIP_PICK, 0.8, 0.8, 0.8, true)
		end
	end)
	recommended:SetMotionScriptsWhileDisabled(true)
	popup.recommended = recommended
	Options.OnChange("fillRecommended", function()
		if popup:IsShown() then
			StartPopup()
		end
	end)
	return popup
end

--- Updates the button and the panel. Called each time the board is redrawn.
function AutoFill.Refresh()
	local canFill = false
	for _, shaman in ipairs(Group.Shown().roster.shamans) do
		canFill = canFill or Group.CanEdit(shaman.name)
	end
	local suggestions
	button.isComplete = false
	if canFill then
		-- The button stays enabled until everything recommended is covered, so that the checkbox in the
		-- panel can always be reached.
		suggestions = Suggest()
		button.isComplete = #suggestions.changes == 0 and #suggestions.unmet == 0
	end
	canFill = canFill and not button.isComplete
	button:SetEnabled(canFill)
	if not canFill then
		popup:Hide()
	elseif popup:IsShown() then
		RefreshPopup(Options.Get("fillRecommended") and suggestions or Suggest(true))
	end
end

--- Creates the button and returns it. The board positions it.
function AutoFill.Create(parent)
	popup = CreatePopup(parent)
	button = Widgets.NewButton(parent, 90, L.FILL_BUTTON, function()
		if popup:IsShown() then
			popup:Hide()
		else
			StartPopup()
			popup:Show()
		end
	end)
	button.popup = popup
	button:SetMotionScriptsWhileDisabled(true)
	Widgets.SetTooltip(button, function()
		GameTooltip:SetText(L.FILL_BUTTON, 1, 1, 1)
		local hasEncounter = EncounterStrip.Selected() ~= nil
		if button.isComplete then
			GameTooltip:AddLine(hasEncounter and L.FILL_COMPLETE or L.FILL_BASIC_COMPLETE, 1, 0.82, 0, true)
		else
			GameTooltip:AddLine(hasEncounter and L.FILL_TIP or L.FILL_TIP_BASIC, 1, 0.82, 0, true)
		end
		if not hasEncounter then
			GameTooltip:AddLine(L.FILL_TIP_PICK, 0.8, 0.8, 0.8, true)
		end
	end)
	return button
end
