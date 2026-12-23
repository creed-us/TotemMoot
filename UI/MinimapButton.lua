local _, ns = ...

--- The minimap button, which is off by default. Left-click opens the window, and right-click
-- opens a menu to choose which tab it opens to.
--
-- Addons that collect minimap buttons, such as EllesmereUI, look for them at login. The button
-- is therefore always created at login, and hidden if the option is off. If one of those addons
-- moves the button, this file stops positioning it.
--
-- The icon turns red when the assignments need attention.

local L = ns.L
local Attention, Group, Options, Widgets = ns.Attention, ns.Group, ns.Options, ns.Widgets

local MinimapButton = {}
ns.MinimapButton = MinimapButton

local EDGE_GAP = 5 -- distance from the edge of the minimap to the center of the button
local CHECK_DELAY = 0.5 -- seconds; combines changes made in quick succession into one check

local button
local placedX, placedY
local checkScheduled = false

--- Returns the button's offset from the center of the minimap for an angle in degrees,
-- counterclockwise from the right.
function MinimapButton.Offset(angle, halfWidth, halfHeight, isRound)
	local x, y = math.cos(math.rad(angle)), math.sin(math.rad(angle))
	if not isRound then
		-- Move the point outward from the circle to the surrounding square.
		local reach = math.max(math.abs(x), math.abs(y))
		x, y = x / reach, y / reach
	end
	return x * (halfWidth + EDGE_GAP), y * (halfHeight + EDGE_GAP)
end

local function Place()
	-- GetMinimapShape is defined by addons that change the shape of the minimap. The game
	-- itself doesn't have it.
	local isRound = not GetMinimapShape or GetMinimapShape() == "ROUND"
	placedX, placedY = MinimapButton.Offset(ns.Settings.account.minimapAngle,
		Minimap:GetWidth() / 2, Minimap:GetHeight() / 2, isRound)
	button:ClearAllPoints()
	button:SetPoint("CENTER", Minimap, "CENTER", placedX, placedY)
end

--- False if another addon has moved the button.
local function IsWhereWePutIt()
	local point, relativeTo, _, x, y = button:GetPoint()
	return button:GetParent() == Minimap and point == "CENTER" and relativeTo == Minimap
		and math.abs(x - placedX) < 1 and math.abs(y - placedY) < 1
end

local function FollowCursor()
	local scale = Minimap:GetEffectiveScale()
	local cursorX, cursorY = GetCursorPosition()
	local centerX, centerY = Minimap:GetCenter()
	ns.Settings.account.minimapAngle =
		math.deg(math.atan2(cursorY / scale - centerY, cursorX / scale - centerX)) % 360
	Place()
end

local function StopDragging(self)
	self:SetScript("OnUpdate", nil)
	self:UnlockHighlight()
end

local function OpenMenu()
	GameTooltip:Hide()
	MenuUtil.CreateContextMenu(button, function(_, root)
		if ns.isShaman then
			root:CreateButton(Widgets.PauseLabel(), Widgets.TogglePause)
			root:CreateDivider()
		end
		root:CreateTitle(L.OPTION_minimapTab)
		Options.AddChoices(root, "minimapTab")
	end)
end

--- Returns the problems that the player can fix, as an array of lines. The leader and assistants
-- get missing basic totems and all warnings. Other shamans get the warnings on their own
-- totems.
local function Problems()
	local group = Group.Shown()
	local roster = group.roster
	if not roster.inGroup or Attention.IsIgnored(group) then
		return {}
	end
	local lines = ns.Roster.IsLeading(roster, roster.me) and Attention.Missing(group, true) or {}
	lines[#lines + 1] = Attention.Warnings(group, function(name)
		return ns.Roster.CanEdit(roster, roster.me, name)
	end)
	return lines
end

--- Updates the color of the icon.
local function CheckSoon()
	if checkScheduled or not Options.Get("minimapButton") then
		return
	end
	checkScheduled = true
	C_Timer.After(CHECK_DELAY, function()
		checkScheduled = false
		button.alert:SetShown(#Problems() > 0)
	end)
end

local function Create()
	button = CreateFrame("Button", "TotemMootMinimapButton", Minimap)
	button:SetSize(31, 31)
	button:SetFrameStrata("MEDIUM")
	button:SetFrameLevel(8) -- above the minimap's border
	button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

	local background = button:CreateTexture(nil, "BACKGROUND")
	background:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
	background:SetSize(24, 24)
	background:SetPoint("CENTER")
	local icon = button:CreateTexture(nil, "ARTWORK")
	button.icon = icon -- other addons use this field to restyle the button
	icon:SetTexture(Widgets.LOGO)
	icon:SetSize(18, 18)
	icon:SetPoint("CENTER")
	-- A red copy of the logo that covers the icon. It is anchored to the icon because other addons
	-- may move or resize it.
	local alert = button:CreateTexture(nil, "ARTWORK", nil, 1)
	button.alert = alert
	alert:SetTexture(Widgets.LOGO)
	alert:SetDesaturated(true)
	alert:SetVertexColor(1, 0.1, 0.1, 0.9)
	alert:SetAllPoints(icon)
	alert:Hide()
	local border = button:CreateTexture(nil, "OVERLAY")
	border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder") -- the ring is in its top left part
	border:SetSize(50, 50)
	border:SetPoint("TOPLEFT")

	button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	button:SetScript("OnClick", function(_, mouseButton)
		if mouseButton == "RightButton" then
			OpenMenu()
		else
			ns.Window.Toggle(Options.Get("minimapTab"))
		end
	end)
	Widgets.SetTooltip(button, function()
		GameTooltip:SetText(L.WINDOW_TITLE, 1, 1, 1)
		for _, line in ipairs(Problems()) do
			GameTooltip:AddLine(line, 1, 0.3, 0.3)
		end
		if ns.isShaman and ns.Trust.IsPaused() then
			GameTooltip:AddLine(L.PAUSED, 1, 0.5, 0.5)
		end
		GameTooltip:AddLine(L.TIP_MINIMAP)
	end)

	button:RegisterForDrag("LeftButton")
	button:SetScript("OnDragStart", function(self)
		GameTooltip:Hide()
		self:LockHighlight()
		self:SetScript("OnUpdate", FollowCursor) -- set only while the button is being dragged
	end)
	button:SetScript("OnDragStop", StopDragging)
	button:SetScript("OnHide", StopDragging)
	Minimap:HookScript("OnSizeChanged", function()
		if IsWhereWePutIt() then
			Place()
		end
	end)
	Place()
end

local function Refresh(enabled)
	-- Use Show and Hide rather than SetShown, because addons that collect buttons hook those
	-- two.
	if enabled then
		button:Show()
		CheckSoon()
	else
		button:Hide()
	end
end

--- Call at login, after other addons have set the shape of the minimap.
function MinimapButton.Start()
	Create()
	Refresh(Options.Get("minimapButton"))
	Options.OnChange("minimapButton", Refresh)
	Group.OnChange(CheckSoon)
	ns.Events.On("PLAYER_ENTERING_WORLD", CheckSoon) -- the selected encounter may be in another zone
end
