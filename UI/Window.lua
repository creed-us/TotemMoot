local _, ns = ...

--- The Totem Moot window and its tabs. Nothing is created until it is first opened.
--
-- A tab is a module with WIDTH, HEIGHT (the same for all tabs) and Create(window), which
-- returns a frame that has a Refresh method. Only the visible tab is refreshed.

local Window = {}
ns.Window = Window

local L = ns.L

local TAB_INDEX = { board = 1, macros = 2 }

local window
local tabs -- array of { label, module, panel }

local function Refresh()
	if window and window:IsShown() then
		tabs[window.current].panel:Refresh()
	end
end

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
	-- Grow to the right, so the tabs stay under the cursor.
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
	PanelTemplates_SetNumTabs(window, #tabs) -- also places the second tab onwards
end

local function CreateWindow()
	tabs = { { label = L.TAB_BOARD, module = ns.Board } }
	if ns.isShaman then
		tabs[2] = { label = L.TAB_MACROS, module = ns.MyMacros }
	end

	window = CreateFrame("Frame", "TotemMootFrame", UIParent, "PortraitFrameTemplate")
	window:Hide()
	window:SetPoint("CENTER")
	window:SetTitle(L.WINDOW_TITLE)
	window:SetPortraitToAsset(ns.Widgets.LOGO)
	window:SetToplevel(true)
	window:EnableMouse(true)
	window:SetMovable(true)
	window:SetClampedToScreen(true)
	window:RegisterForDrag("LeftButton")
	window:SetScript("OnDragStart", function(self)
		self:StartMoving()
	end)
	window:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
	end)
	table.insert(UISpecialFrames, "TotemMootFrame") -- closes with Escape
	window.tabs = tabs

	if #tabs > 1 then
		CreateTabButtons()
	end
	-- A shaman on their own has nothing to plan with others, so start with their macros.
	SelectTab(#tabs > 1 and not IsInGroup() and 2 or 1)

	window:HookScript("OnShow", function()
		PlaySound(SOUNDKIT.IG_CHARACTER_INFO_OPEN)
		Refresh()
	end)
	window:HookScript("OnHide", function()
		PlaySound(SOUNDKIT.IG_CHARACTER_INFO_CLOSE)
	end)

	ns.Apply.onApplied = Refresh
	ns.Group.onChanged = Refresh
end

--- Opens the window on `tab`, "board" or "macros". With anything else, or for a character
-- without that tab, it opens on whichever was last used.
function Window.Open(tab)
	if not window then
		CreateWindow()
	end
	local index = TAB_INDEX[tab]
	if index and tabs[index] then
		SelectTab(index)
	end
	window:Show()
end

--- Closes the window, or opens it as Window.Open does.
function Window.Toggle(tab)
	if window and window:IsShown() then
		window:Hide()
	else
		Window.Open(tab)
	end
end

function Window.ShowBoard()
	Window.Open("board")
end
