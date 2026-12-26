local _, ns = ...

--- The main window and its tabs. The window is created when it is first opened.
--
-- A tab is a module with WIDTH, HEIGHT (the same for all tabs) and Create(window). Create
-- returns a frame with a Refresh method. Only the visible tab is refreshed. For the D-pad, the frame also has
-- GetLines, which is described in UI/Gamepad.lua, and `start`, the button to start on.

local Window = {}
ns.Window = Window

local L = ns.L
local Gamepad, Widgets = ns.Gamepad, ns.Widgets

local TAB_INDEX = { board = 1, macros = 2 }

local window, host
local tabs -- array of { label, module, panel }

local function Refresh()
	if window and window:IsShown() then
		local newest = ns.Version.Newest()
		window.update:SetText(newest and L.UPDATE_SHORT:format(newest) or "")
		tabs[window.current].panel:Refresh()
	end
end

local function SavePosition()
	local left, top, scale = window:GetLeft(), window:GetTop(), window:GetScale()
	if left and top then
		ns.Settings.account.windowPosition = { left = left * scale, top = top * scale }
	end
end

--- True if the window opens where it was last time. A locked window does too.
local function KeepsPosition()
	return ns.Options.Get("rememberPosition") or ns.Options.Get("lockPosition")
end

for _, option in ipairs({ "rememberPosition", "lockPosition" }) do
	ns.Options.OnChange(option, function()
		if not KeepsPosition() then
			ns.Settings.account.windowPosition = nil
		elseif window then
			SavePosition()
		end
	end)
end

ns.Options.OnChange("windowSize", function(percent)
	ns.TrustedList.Resize(percent)
	if window then
		Widgets.Resize(window, percent)
		Widgets.ResizePopup()
		if KeepsPosition() then
			SavePosition()
		end
	end
end)

local function SelectTab(index)
	window.current = index
	for position, tab in ipairs(tabs) do
		if position == index and not tab.panel then
			tab.panel = tab.module.Create(window)
			tab.panel:SetAllPoints()
		end
		if tab.panel then
			tab.panel:SetShown(position == index)
		end
	end
	-- Anchor the window at its left edge while the width changes, so that the tabs stay where
	-- they are.
	local left, top = window:GetLeft(), window:GetTop()
	if left and top then
		window:ClearAllPoints()
		window:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
	end
	window:SetSize(tabs[index].module.WIDTH, tabs[index].module.HEIGHT)
	if #tabs > 1 then
		PanelTemplates_SetTab(window, index)
	end
	Refresh()
end

local function CreateTabButtons()
	for index, tab in ipairs(tabs) do
		local button = CreateFrame("Button", "TotemMootFrameTab" .. index, window, "PanelTabButtonTemplate")
		button:SetID(index)
		button:SetText(tab.label)
		button:SetScript("OnClick", function()
			PlaySound(SOUNDKIT.IG_CHARACTER_INFO_TAB)
			SelectTab(index)
		end)
		if index == 1 then
			button:SetPoint("TOPLEFT", window, "BOTTOMLEFT", 11, 2)
		end
		tab.button = button
	end
	PanelTemplates_SetNumTabs(window, #tabs) -- also positions every tab after the first
end

--- Returns the lines of buttons for the D-pad; see UI/Gamepad.lua.
local function GetLines()
	local lines, tabButtons = { { window.CloseButton } }, {}
	for _, line in ipairs(tabs[window.current].panel.GetLines()) do
		lines[#lines + 1] = line
	end
	for index, tab in ipairs(tabs) do
		tabButtons[index] = tab.button
	end
	lines[#lines + 1] = tabButtons
	return lines
end

--- Gives the D-pad to the window. Returns true if it didn't have it before and has it now.
local function Focus()
	return Gamepad.Focus(host, tabs[window.current].panel.start)
end

local function CreateWindow()
	tabs = { { label = L.TAB_BOARD, module = ns.Board } }
	if ns.isShaman then
		tabs[2] = { label = L.TAB_MACROS, module = ns.MyMacros }
	end

	host = Gamepad.NewHost(false, function()
		window:Hide()
	end, GetLines)
	window = CreateFrame("Frame", "TotemMootFrame", host, "PortraitFrameTemplate")
	window:Hide()
	local scale = ns.Options.Get("windowSize") / 100
	window:SetScale(scale)
	local position = ns.Settings.account.windowPosition
	if position then
		window:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", position.left / scale, position.top / scale)
	else
		window:SetPoint("CENTER")
	end
	window:SetTitle(L.WINDOW_TITLE)
	window.update = window.TitleContainer:CreateFontString(nil, "OVERLAY", "GameFontGreenSmall")
	window.update:SetPoint("RIGHT", -4, 0)
	window:SetPortraitToAsset(Widgets.LOGO)
	window:SetToplevel(true)
	window:EnableMouse(true)
	window:SetMovable(true)
	window:SetClampedToScreen(true)
	window:RegisterForDrag("LeftButton")
	window:SetScript("OnDragStart", function(self)
		if not ns.Options.Get("lockPosition") then
			self:StartMoving()
		end
	end)
	window:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		self:SetUserPlaced(false) -- otherwise the game may restore the position by itself
		if KeepsPosition() then
			SavePosition()
		end
	end)
	table.insert(UISpecialFrames, "TotemMootFrame") -- lets Escape close the window
	window.tabs = tabs

	if #tabs > 1 then
		CreateTabButtons()
	end
	-- A shaman who isn't in a group starts on My Macros.
	SelectTab(#tabs > 1 and not IsInGroup() and 2 or 1)

	window:HookScript("OnShow", function()
		PlaySound(SOUNDKIT.IG_CHARACTER_INFO_OPEN)
		Refresh()
	end)
	window:HookScript("OnHide", function()
		PlaySound(SOUNDKIT.IG_CHARACTER_INFO_CLOSE)
		Gamepad.Release(host)
	end)

	ns.Apply.onApplied = Refresh
	ns.Group.OnChange(Refresh)
end

--- Opens the window on `tab`, "board" or "macros". If `tab` is anything else, or isn't available
-- to this character, the window opens on the last tab used. It opens in the center of the screen unless its
-- position is kept.
function Window.Open(tab)
	if not window then
		CreateWindow()
	end
	local index = TAB_INDEX[tab]
	if index and tabs[index] then
		SelectTab(index)
	end
	if not window:IsShown() and not KeepsPosition() then
		window:ClearAllPoints()
		window:SetPoint("CENTER")
	end
	window:Show()
	Focus()
end

--- Closes the window if it is open. Otherwise opens it; see Window.Open. If the window has lost the
-- D-pad because of combat, it gets it back and stays open.
function Window.Toggle(tab)
	if not window or not window:IsShown() then
		Window.Open(tab)
	elseif not Focus() then
		window:Hide()
	end
end

--- True while the player can see the Moot Board.
function Window.IsBoardOpen()
	return window ~= nil and window:IsShown() and window.current == TAB_INDEX.board
end

function Window.ShowBoard()
	Window.Open("board")
end
