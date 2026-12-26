local _, ns = ...

--- The window for editing the list of trusted players and guilds. It opens from the gear menu on
-- My Macros and from the game's options page. Core/Trust.lua applies the list.

local TrustedList = {}
ns.TrustedList = TrustedList

local L = ns.L
local Gamepad, Trust, Widgets = ns.Gamepad, ns.Trust, ns.Widgets

local WIDTH, HEIGHT = 360, 420
local MARGIN, LINE_HEIGHT, BUTTON_WIDTH = 16, 22, 106
local LIST_TOP = -146
local MAX_LETTERS = 60
local MENU_HEIGHT = 400
local HEADINGS = { players = L.TRUSTED_PLAYERS, guilds = L.TRUSTED_GUILDS }

local window, host

-------------------------------------------------------------------------------
-- Names
-------------------------------------------------------------------------------

--- Tidies a typed name. Addon messages use the characters removed here as separators.
local function Tidy(text)
	text = text:gsub("[,;|:=]", " "):gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
	return text
end

--- Returns the full name of the player meant by `text`, or nil if the surname is missing. The first
-- name is enough for a member of the group if no other member has the same one.
local function FindPlayer(text)
	text = text:gsub("%-", " ")
	local key, match, isUnique = Trust.Key(text), nil, true
	for name in pairs(ns.Group.Live().roster.members) do
		if Trust.Key(name) == key then
			return name
		elseif Trust.Key(name:match("^%S+")) == key then
			isUnique = match == nil
			match = name
		end
	end
	if match and isUnique then
		return match
	elseif not text:find(" ", 1, true) then
		return nil
	end
	return (text:gsub("^%l", string.upper):gsub(" %l", string.upper))
end

local function Add(list)
	local text = Tidy(window.input:GetText())
	if text == "" then
		return
	end
	local name = text
	if list == "players" then
		name = FindPlayer(text)
	end
	window.message:SetText(name and "" or L.TRUSTED_NEED_SURNAME)
	if name then
		window.input:SetText("")
		window.input:ClearFocus()
		Trust.SetListed(list, name, true)
		TrustedList.Refresh()
	end
end

-------------------------------------------------------------------------------
-- The menu of group members
-------------------------------------------------------------------------------

local function AddCheckboxes(root, list, names)
	table.sort(names)
	root:CreateTitle(HEADINGS[list])
	for _, name in ipairs(names) do
		root:CreateCheckbox(name, function()
			return Trust.IsListed(list, name)
		end, function()
			Trust.SetListed(list, name, not Trust.IsListed(list, name))
			TrustedList.Refresh()
		end)
	end
end

local function BuildGroupMenu(root)
	local roster = ns.Group.Live().roster
	if not roster.inGroup then
		root:CreateTitle(L.TRUSTED_SOLO)
		return
	end
	root:SetScrollMode(MENU_HEIGHT)
	local players, guilds, isAdded = {}, {}, {}
	for name in pairs(roster.members) do
		if name ~= roster.me then
			players[#players + 1] = name
			local guild = Trust.GuildOf(name)
			if guild and not isAdded[guild] then
				isAdded[guild] = true
				guilds[#guilds + 1] = guild
			end
		end
	end
	if #guilds > 0 then
		AddCheckboxes(root, "guilds", guilds)
	end
	AddCheckboxes(root, "players", players)
end

-------------------------------------------------------------------------------
-- The list
-------------------------------------------------------------------------------

local function NewLine(parent)
	local line = CreateFrame("Frame", nil, parent)
	line:SetSize(WIDTH - 60, LINE_HEIGHT)
	line.text = line:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	line.text:SetPoint("LEFT", 4, 0)
	line.text:SetPoint("RIGHT", -80, 0)
	line.text:SetJustifyH("LEFT")
	line.text:SetWordWrap(false)
	line.remove = Widgets.NewButton(line, 70, L.TRUSTED_REMOVE, function()
		Trust.SetListed(line.list, line.name, false)
		TrustedList.Refresh()
	end)
	line.remove:SetHeight(LINE_HEIGHT - 2)
	line.remove:SetPoint("RIGHT", -2, 0)
	return line
end

--- Redraws the list if the window is open.
function TrustedList.Refresh()
	if not window or not window:IsShown() then
		return
	end
	local lines, count = window.list.lines, 0
	local function AddLine(font, text, list)
		count = count + 1
		local line = lines[count] or NewLine(window.list)
		lines[count] = line
		line:SetPoint("TOPLEFT", 0, -(count - 1) * LINE_HEIGHT)
		line.list, line.name = list, text
		line.text:SetFontObject(font)
		line.text:SetText(text)
		line.remove:SetShown(list ~= nil)
		line:Show()
	end
	for _, list in ipairs({ "players", "guilds" }) do
		local names = Trust.Listed(list)
		if #names > 0 then
			AddLine("GameFontNormalSmall", HEADINGS[list])
		end
		for _, name in ipairs(names) do
			AddLine("GameFontHighlightSmall", name, list)
		end
	end
	for index = count + 1, #lines do
		lines[index]:Hide()
	end
	window.list:SetHeight(math.max(1, count * LINE_HEIGHT))
	window.empty:SetShown(count == 0)
	Gamepad.Update()
end

-------------------------------------------------------------------------------
-- The window
-------------------------------------------------------------------------------

--- Returns the lines of buttons for the D-pad; see UI/Gamepad.lua.
local function GetLines()
	local lines = {
		{ window.close },
		{ window.input },
		{ window.addPlayer, window.addGuild, window.fromGroup },
	}
	for _, line in ipairs(window.list.lines) do
		lines[#lines + 1] = { line.remove, scroll = window.scroll }
	end
	return lines
end

local function CreateWindow()
	host = Gamepad.NewHost(true, function()
		window:Hide()
	end, GetLines)
	window = CreateFrame("Frame", "TotemMootTrustedFrame", host, "DefaultPanelTemplate")
	window:Hide()
	window:SetFrameStrata("DIALOG") -- above the Moot Board and the game's options
	window:SetToplevel(true)
	window:SetSize(WIDTH, HEIGHT)
	window:SetScale(ns.Options.Get("windowSize") / 100)
	window:SetPoint("CENTER")
	window:SetTitle(L.OPTION_trustedList)
	window:EnableMouse(true)
	window:SetMovable(true)
	window:SetClampedToScreen(true)
	window:RegisterForDrag("LeftButton")
	window:SetScript("OnDragStart", window.StartMoving)
	window:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		self:SetUserPlaced(false) -- otherwise the game may restore the position by itself
	end)
	window.close = CreateFrame("Button", nil, window, "UIPanelCloseButtonDefaultAnchors")
	table.insert(UISpecialFrames, "TotemMootTrustedFrame") -- lets Escape close the window

	Widgets.NewText(window, "GameFontHighlightSmall", MARGIN, -34, L.TRUSTED_INTRO):SetWidth(WIDTH - 2 * MARGIN)

	local input = CreateFrame("EditBox", nil, window, "InputBoxInstructionsTemplate")
	window.input = input
	input:SetAutoFocus(false)
	input:SetMaxLetters(MAX_LETTERS)
	input:SetSize(WIDTH - 2 * MARGIN - 8, 22)
	input:SetPoint("TOPLEFT", MARGIN + 6, -66)
	input.Instructions:SetText(L.TRUSTED_HINT)
	input:SetScript("OnEnterPressed", input.ClearFocus)

	window.addPlayer = Widgets.NewButton(window, BUTTON_WIDTH, L.TRUSTED_ADD_PLAYER, function()
		Add("players")
	end)
	window.addPlayer:SetPoint("TOPLEFT", MARGIN, -94)
	window.addGuild = Widgets.NewButton(window, BUTTON_WIDTH, L.TRUSTED_ADD_GUILD, function()
		Add("guilds")
	end)
	window.addGuild:SetPoint("LEFT", window.addPlayer, "RIGHT", 4, 0)
	window.fromGroup = Widgets.NewDropdown(window, MARGIN + 2 * BUTTON_WIDTH + 8, -93, BUTTON_WIDTH + 2, BuildGroupMenu)
	window.fromGroup:SetSelectionText(function()
		return L.TRUSTED_FROM_GROUP
	end)
	window.message = Widgets.NewText(window, "GameFontRedSmall", MARGIN, -126, "")

	local inset = CreateFrame("Frame", nil, window, "InsetFrameTemplate")
	inset:SetPoint("TOPLEFT", 10, LIST_TOP)
	inset:SetPoint("BOTTOMRIGHT", -8, 10)
	local scroll = CreateFrame("ScrollFrame", nil, inset, "ScrollFrameTemplate")
	scroll:SetPoint("TOPLEFT", 6, -5)
	scroll:SetPoint("BOTTOMRIGHT", -24, 5)
	scroll.ScrollBar:SetHideIfUnscrollable(true)
	Gamepad.Skip(scroll.ScrollBar)
	window.scroll = scroll
	window.list = CreateFrame("Frame", nil, scroll)
	window.list:SetSize(WIDTH - 60, 1)
	window.list.lines = {}
	scroll:SetScrollChild(window.list)
	window.empty = inset:CreateFontString(nil, "ARTWORK", "GameFontDisable")
	window.empty:SetPoint("CENTER")
	window.empty:SetText(L.TRUSTED_EMPTY)

	window:SetScript("OnShow", function(self)
		TrustedList.Refresh()
		Gamepad.Focus(host, self.fromGroup)
	end)
	window:SetScript("OnHide", function(self)
		self.message:SetText("")
		Gamepad.Release(host)
	end)
end

--- Changes the size of the window, in percent of the normal size.
function TrustedList.Resize(percent)
	if window then
		Widgets.Resize(window, percent)
	end
end

--- Opens the window, or closes it if it is open.
function TrustedList.Toggle()
	if not window then
		CreateWindow()
	end
	window:SetShown(not window:IsShown())
end
