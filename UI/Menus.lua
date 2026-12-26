local _, ns = ...

--- Opens the addon's menus.
--
-- With a mouse and keyboard they are the game's own menus. With a controller, the game's menus can't be
-- used: opening or closing one from an addon marks the state that decides who has the D-pad as the
-- addon's, and the game then blocks its own action bars. The same entries are shown in a list instead.
--
-- A menu is described by a function build(root), which adds the entries. Both kinds of menus have the
-- functions CreateTitle, CreateDivider, CreateButton, CreateCheckbox, CreateRadio, CreateTemplate and
-- SetScrollMode. What CreateButton returns can have entries of its own, which become a submenu. The list only
-- supports one template: MinimalSliderWithSteppersTemplate.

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

function Entry:CreateTemplate(template)
	return Add(self, { kind = "slider", template = template })
end

--- `initialize(frame)` is called whenever the slider is drawn, and returns its width and height.
function Entry:AddInitializer(initialize)
	self.initialize = initialize
end

--- `reset(frame)` is called before the frame is used again, and when the list closes.
function Entry:AddResetter(reset)
	self.reset = reset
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
end

local function NewTitle(parent)
	local title = parent:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	title:SetHeight(LINE_HEIGHT)
	return title
end

local function NewDivider(parent)
	local divider = parent:CreateTexture(nil, "ARTWORK")
	divider:SetHeight(1)
	divider:SetColorTexture(1, 1, 1, 0.2)
	return divider
end

local function NewSlider(parent, template)
	local slider = CreateFrame("Frame", nil, parent, template)
	Gamepad.Skip(slider.Slider) -- the D-pad stops at the arrows beside it
	return slider
end

local function ResetSliders()
	for _, slider in ipairs(list.sliders) do
		if slider.entry then
			slider.entry.reset(slider)
			slider.entry = nil
		end
	end
end

local function GetLines()
	return list.order
end

--- Scrolls so that what is `top` below the start of the list is in the middle, as far as possible.
local function ScrollTo(top, height, view)
	list.scroll:UpdateScrollChildRect() -- the height of the content has just changed
	list.scroll:SetVerticalScroll(math.max(0, math.min(top + LINE_HEIGHT / 2 - view / 2, height - view)))
end

--- Shows the last menu in the path. Returns the button to start on: the one of the submenu that was just
-- left, otherwise the selected one, otherwise the first.
function Draw(leftSubmenu)
	local menu = list.path[#list.path]
	local height, width = 0, MIN_WIDTH
	local first, start
	local tops = {} -- [button] = how far it is below the start of the list
	ResetSliders()
	list.order = {} -- the lines for the D-pad, as described in UI/Gamepad.lua
	for _, pool in ipairs(list.pools) do
		pool.used = 0
	end

	local function Next(pool, create, ...)
		pool.used = pool.used + 1
		local region = pool[pool.used] or create(list.content, ...)
		pool[pool.used] = region
		region:SetPoint("TOPLEFT", 0, -height)
		return region
	end
	local function AddTitle(text)
		local title = Next(list.titles, NewTitle)
		title:SetText(text)
		width = math.max(width, title:GetStringWidth())
		height = height + LINE_HEIGHT
	end
	local function AddLine(entry)
		local line = Next(list.lines, NewLine)
		SetLine(line, entry)
		tops[line] = height
		table.insert(list.order, { line, scroll = list.scroll })
		width = math.max(width, TEXT_LEFT + line.label:GetStringWidth() + ARROW_WIDTH)
		height = height + LINE_HEIGHT
		if entry.kind ~= "back" then
			first = first or line
		end
		if entry == leftSubmenu or not start and entry.kind == "radio" and entry.isSelected(entry.data) then
			start = line
		end
	end
	local function AddSlider(entry)
		local slider = Next(list.sliders, NewSlider, entry.template)
		slider.entry = entry
		local sliderWidth, sliderHeight = entry.initialize(slider)
		slider:SetHeight(sliderHeight)
		tops[slider.Back] = height
		table.insert(list.order, { slider.Back, slider.Forward, scroll = list.scroll })
		width = math.max(width, sliderWidth)
		height = height + sliderHeight
		first = first or slider.Back
	end

	if #list.path > 1 then
		AddLine({ kind = "back", text = L.MENU_BACK, isEnabled = true })
		AddTitle(menu.text)
	end
	for _, entry in ipairs(menu) do
		if entry.kind == "title" then
			AddTitle(entry.text)
		elseif entry.kind == "divider" then
			Next(list.dividers, NewDivider):SetPoint("TOPLEFT", 0, -height - math.floor(DIVIDER_HEIGHT / 2))
			height = height + DIVIDER_HEIGHT
		elseif entry.kind == "slider" then
			AddSlider(entry)
		else
			AddLine(entry)
		end
	end
	for _, pool in ipairs({ list.lines, list.dividers, list.sliders }) do
		for _, region in ipairs(pool) do
			region:SetWidth(width)
		end
	end
	for _, pool in ipairs(list.pools) do
		for index, region in ipairs(pool) do
			region:SetShown(index <= pool.used)
		end
	end

	RefreshLines()
	local view = math.min(height, MAX_HEIGHT)
	list.content:SetSize(width, height)
	list.scroll:SetSize(width, view)
	list:SetSize(width + 2 * MARGIN + (height > view and SCROLL_BAR_SPACE or 0), view + 2 * MARGIN)
	start = start or first
	ScrollTo(tops[start] or 0, height, view)
	Gamepad.Update()
	return start
end

local function OnCombatStarted()
	list:Hide()
end

local function CreateList()
	local host = Gamepad.NewHost(true, GoBack, GetLines)
	local frame = Widgets.NewPanel(host, MIN_WIDTH, LINE_HEIGHT)
	frame:SetFrameStrata("FULLSCREEN_DIALOG") -- above the addon's panels, like the game's menus
	frame:SetClampedToScreen(true)
	frame.host = host
	frame.lines, frame.titles, frame.dividers, frame.sliders = {}, {}, {}, {}
	frame.pools = { frame.lines, frame.titles, frame.dividers, frame.sliders }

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
		ResetSliders()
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
	-- Not attached to the owner, which moves when the slider in the list changes the window's size.
	list:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", owner:GetLeft(), owner:GetBottom() - 2)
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
