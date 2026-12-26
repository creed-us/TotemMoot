local _, ns = ...

--- Opens the addon's menus.
--
-- With a mouse and keyboard they are the game's own menus. With a controller, the game's menus can't be
-- used: opening or closing one from an addon marks the state that decides who has the D-pad as the
-- addon's, and the game then blocks its own action bars. The same entries are shown in a list instead.
--
-- A menu is described by a function build(root), which adds the entries. Both kinds of menus have the
-- functions CreateTitle, CreateDivider, CreateButton, CreateCheckbox, CreateRadio and SetScrollMode. What
-- CreateButton returns can have entries of its own, which become a submenu.

local Menus = {}
ns.Menus = Menus

local L = ns.L
local Events, Gamepad, Widgets = ns.Events, ns.Gamepad, ns.Widgets

local MIN_WIDTH = 170
local MAX_HEIGHT = 420
local LINE_HEIGHT = 22
local DIVIDER_HEIGHT = 9
local MARGIN = 10
local TEXT_LEFT = 24 -- leaves space for the checkbox
local ARROW_WIDTH = 18
local SCROLL_BAR_SPACE = 20

-- The artwork of the game's menus: the box, and what is drawn on it if the entry is selected.
local BOXES = {
	checkbox = { "common-dropdown-ticksquare", "common-dropdown-icon-checkmark-yellow" },
	radio = { "common-dropdown-tickradial", "common-dropdown-icon-radialtick-yellow" },
}

local list -- the frame, created when it is first needed
local hooked = setmetatable({}, { __mode = "k" }) -- [owner] = true

-------------------------------------------------------------------------------
-- Entries
-------------------------------------------------------------------------------

--- An entry of a menu, and also an array of the entries in its submenu. The menu itself is one too.
local Entry = {}
Entry.__index = Entry

local function Add(menu, entry)
	entry.isEnabled = true
	menu[#menu + 1] = setmetatable(entry, Entry)
	return entry
end

function Entry:CreateTitle(text)
	return Add(self, { kind = "title", text = text })
end

function Entry:CreateDivider()
	return Add(self, { kind = "divider" })
end

function Entry:CreateButton(text, select, data)
	return Add(self, { kind = "button", text = text, select = select, data = data })
end

function Entry:CreateCheckbox(text, isSelected, select, data)
	return Add(self, { kind = "checkbox", text = text, isSelected = isSelected, select = select, data = data })
end

function Entry:CreateRadio(text, isSelected, select, data)
	return Add(self, { kind = "radio", text = text, isSelected = isSelected, select = select, data = data })
end

--- `isEnabled` is true, false, or a function that returns one of them, as in the game's menus.
function Entry:SetEnabled(isEnabled)
	self.isEnabled = isEnabled
end

function Entry:SetTooltip(build)
	self.tooltip = build
end

function Entry:SetScrollMode() end -- the list scrolls whenever it is too long

-------------------------------------------------------------------------------
-- The list
-------------------------------------------------------------------------------

local Draw

local function IsEnabled(entry)
	if type(entry.isEnabled) == "function" then
		return entry.isEnabled()
	end
	return entry.isEnabled
end

--- Updates which lines are ticked and which are grayed out.
local function RefreshLines()
	for _, line in ipairs(list.lines) do
		if line:IsShown() then
			local entry = line.entry
			local isEnabled = IsEnabled(entry)
			line.tick:SetShown(BOXES[entry.kind] ~= nil and entry.isSelected(entry.data) or false)
			line.label:SetFontObject(isEnabled and "GameFontHighlight" or "GameFontDisable")
			line:SetEnabled(isEnabled)
		end
	end
end

--- Returns to the menu that the submenu was opened from. Closes the list if it doesn't show a submenu.
local function GoBack()
	if #list.path > 1 then
		local submenu = table.remove(list.path)
		Gamepad.Select(list.host, Draw(submenu))
	else
		list:Hide()
	end
end

local function OnClick(line)
	local entry, onPicked = line.entry, list.onPicked
	PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
	if entry.kind == "back" then
		GoBack()
	elseif #entry > 0 then
		table.insert(list.path, entry)
		Gamepad.Select(list.host, Draw())
	elseif entry.kind == "button" then
		list:Hide() -- first, because the entry may open a window, which then gets the D-pad
		entry.select(entry.data)
	else
		entry.select(entry.data)
		if entry.kind == "checkbox" then
			RefreshLines()
		else
			list:Hide()
		end
	end
	if onPicked then
		onPicked()
	end
end

local function NewLine(parent)
	local line = CreateFrame("Button", nil, parent)
	line:SetHeight(LINE_HEIGHT)
	line.box = line:CreateTexture(nil, "ARTWORK")
	line.box:SetPoint("LEFT", 2, 0)
	line.tick = line:CreateTexture(nil, "OVERLAY")
	line.label = line:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	line.label:SetPoint("LEFT", TEXT_LEFT, 0)
	line.label:SetJustifyH("LEFT")
	line.label:SetWordWrap(false)
	line.arrow = line:CreateTexture(nil, "ARTWORK")
	line.arrow:SetSize(16, 16)
	line.arrow:SetPoint("RIGHT")
	line.arrow:SetTexture("Interface\\ChatFrame\\ChatFrameExpandArrow")
	line:SetHighlightTexture("Interface\\Buttons\\UI-Listbox-Highlight2", "ADD")
	line:SetMotionScriptsWhileDisabled(true)
	line:SetScript("OnClick", OnClick)
	line:SetScript("OnEnter", function(self)
		if self.entry.tooltip then
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			self.entry.tooltip(GameTooltip)
			GameTooltip:Show()
		end
	end)
	line:SetScript("OnLeave", GameTooltip_Hide)
	return line
end

local function SetLine(line, entry)
	local box = BOXES[entry.kind]
	line.entry = entry
	line.label:SetText(entry.text)
	line.arrow:SetShown(#entry > 0)
	line.box:SetShown(box ~= nil)
	if box then
		line.box:SetAtlas(box[1], true)
		line.tick:SetAtlas(box[2], true)
		line.tick:ClearAllPoints()
		if entry.kind == "checkbox" then
			line.tick:SetPoint("CENTER", line.box, "CENTER", 2, 1)
		else
			line.tick:SetPoint("TOPLEFT", line.box, "TOPLEFT")
		end
	end
	line:Show()
end

--- Scrolls so that the line is in the middle, as far as possible.
local function ScrollTo(line, height, view)
	list.scroll:UpdateScrollChildRect() -- the height of the content has just changed
	local offset = line and line.top + LINE_HEIGHT / 2 - view / 2 or 0
	list.scroll:SetVerticalScroll(math.max(0, math.min(offset, height - view)))
end

--- Shows the last menu in the path. Returns the line to start on: the one of the submenu that was just
-- left, otherwise the selected one, otherwise the first.
function Draw(leftSubmenu)
	local menu = list.path[#list.path]
	local lines, titles, dividers = 0, 0, 0
	local height, width = 0, MIN_WIDTH
	local first, start

	local function Next(pool, index, create)
		pool[index] = pool[index] or create(list.content)
		pool[index]:SetPoint("TOPLEFT", 0, -height)
		pool[index]:Show()
		return pool[index]
	end
	local function AddTitle(text)
		titles = titles + 1
		local title = Next(list.titles, titles, function(parent)
			local new = parent:CreateFontString(nil, "ARTWORK", "GameFontNormal")
			new:SetHeight(LINE_HEIGHT)
			return new
		end)
		title:SetText(text)
		width = math.max(width, title:GetStringWidth())
		height = height + LINE_HEIGHT
	end
	local function AddLine(entry)
		lines = lines + 1
		local line = Next(list.lines, lines, NewLine)
		SetLine(line, entry)
		line.top = height
		width = math.max(width, TEXT_LEFT + line.label:GetStringWidth() + ARROW_WIDTH)
		height = height + LINE_HEIGHT
		if entry.kind ~= "back" then
			first = first or line
		end
		if entry == leftSubmenu or not start and entry.kind == "radio" and entry.isSelected(entry.data) then
			start = line
		end
	end

	if #list.path > 1 then
		AddLine({ kind = "back", text = L.MENU_BACK, isEnabled = true })
		AddTitle(menu.text)
	end
	for _, entry in ipairs(menu) do
		if entry.kind == "title" then
			AddTitle(entry.text)
		elseif entry.kind == "divider" then
			dividers = dividers + 1
			local divider = Next(list.dividers, dividers, function(parent)
				local new = parent:CreateTexture(nil, "ARTWORK")
				new:SetHeight(1)
				new:SetColorTexture(1, 1, 1, 0.2)
				return new
			end)
			divider:SetPoint("TOPLEFT", 0, -height - math.floor(DIVIDER_HEIGHT / 2))
			height = height + DIVIDER_HEIGHT
		else
			AddLine(entry)
		end
	end
	for _, pool in ipairs({ list.lines, list.dividers }) do
		for _, region in ipairs(pool) do
			region:SetWidth(width)
		end
	end
	for pool, count in pairs({ [list.lines] = lines, [list.titles] = titles, [list.dividers] = dividers }) do
		for index = count + 1, #pool do
			pool[index]:Hide()
		end
	end

	RefreshLines()
	local view = math.min(height, MAX_HEIGHT)
	list.content:SetSize(width, height)
	list.scroll:SetSize(width, view)
	list:SetSize(width + 2 * MARGIN + (height > view and SCROLL_BAR_SPACE or 0), view + 2 * MARGIN)
	start = start or first
	ScrollTo(start, height, view)
	return start
end

local function OnCombatStarted()
	list:Hide()
end

local function CreateList()
	local host = Gamepad.NewHost(true, GoBack)
	local frame = Widgets.NewPanel(host, MIN_WIDTH, LINE_HEIGHT)
	frame:SetFrameStrata("FULLSCREEN_DIALOG") -- above the addon's panels, like the game's menus
	frame:SetClampedToScreen(true)
	frame.host = host
	frame.lines, frame.titles, frame.dividers = {}, {}, {}

	frame.scroll = CreateFrame("ScrollFrame", nil, frame, "ScrollFrameTemplate")
	frame.scroll:SetPoint("TOPLEFT", MARGIN, -MARGIN)
	frame.scroll.ScrollBar:SetHideIfUnscrollable(true)
	Gamepad.Skip(frame.scroll.ScrollBar)
	frame.content = CreateFrame("Frame", nil, frame.scroll)
	frame.scroll:SetScrollChild(frame.content)

	frame:SetScript("OnShow", function(self)
		self:RegisterEvent("GLOBAL_MOUSE_DOWN")
		Events.On("PLAYER_REGEN_DISABLED", OnCombatStarted)
	end)
	frame:SetScript("OnHide", function(self)
		self:UnregisterEvent("GLOBAL_MOUSE_DOWN")
		Events.Off("PLAYER_REGEN_DISABLED", OnCombatStarted)
		GameTooltip_Hide()
		self:Hide() -- also runs when the whole interface is hidden, so that the list doesn't reappear with it
		Gamepad.Release(host)
	end)
	frame:SetScript("OnEvent", function(self)
		if not self:IsMouseOver() and not self.owner:IsMouseOver() then
			self:Hide() -- clicking outside the list closes it
		end
	end)
	return frame
end

--- Opens the list below `owner`, or closes it if it is already open there. `onPicked` is optional, and is
-- called after each choice.
local function ToggleList(owner, build, onPicked)
	list = list or CreateList()
	local wasOpen = list:IsShown() and list.owner == owner
	list:Hide()
	if wasOpen then
		return
	end
	local menu = setmetatable({}, Entry)
	build(menu)
	if #menu == 0 then
		return
	end

	if not hooked[owner] then
		hooked[owner] = true
		owner:HookScript("OnHide", function()
			if list.owner == owner then
				list:Hide()
			end
		end)
	end
	list.owner, list.path, list.onPicked = owner, { menu }, onPicked
	Widgets.MatchScale(list, owner)
	list:ClearAllPoints()
	list:SetPoint("TOPLEFT", owner, "BOTTOMLEFT", 0, -2)
	local start = Draw()
	list:Show()
	Gamepad.Focus(list.host, start)
end

-------------------------------------------------------------------------------
-- Public functions
-------------------------------------------------------------------------------

--- Opens a menu that belongs to `owner`.
function Menus.Open(owner, build)
	if Gamepad.IsOn() then
		ToggleList(owner, build)
	else
		MenuUtil.CreateContextMenu(owner, function(_, root)
			build(root)
		end)
	end
end

--- Sets the menu of a dropdown. `build` is also called when the dropdown needs its text.
function Menus.SetUp(dropdown, build)
	dropdown:SetupMenu(function(_, root)
		build(root)
	end)
	local OpenMenu = dropdown.OpenMenu
	function dropdown:OpenMenu() -- called when the dropdown is clicked
		if not Gamepad.IsOn() then
			OpenMenu(self)
		elseif self:IsEnabled() then
			ToggleList(self, build, function()
				self:GenerateMenu() -- updates the text
			end)
		end
	end
end
