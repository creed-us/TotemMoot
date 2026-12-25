local _, ns = ...

--- The minimap button, which is off by default. Left-click opens the window. Right-click opens a
-- menu to pause assignments, open the options and choose which tab the button opens.
--
-- Addons that collect minimap buttons, such as EllesmereUI, look for them at login. The button
-- is therefore always created at login, and hidden if the option is off. If one of those addons
-- moves the button, this file stops positioning it.
--
-- The icon changes color when the assignments need attention. For shamans, the tooltip lists the
-- totems in use.

local L = ns.L
local Attention, Group, Loadout = ns.Attention, ns.Group, ns.Loadout
local Options, Widgets = ns.Options, ns.Widgets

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
	placedX, placedY =
		MinimapButton.Offset(ns.Settings.account.minimapAngle, Minimap:GetWidth() / 2, Minimap:GetHeight() / 2, isRound)
	button:ClearAllPoints()
	button:SetPoint("CENTER", Minimap, "CENTER", placedX, placedY)
end

--- False if another addon has moved the button.
local function IsWhereWePutIt()
	local point, relativeTo, _, x, y = button:GetPoint()
	return button:GetParent() == Minimap
		and point == "CENTER"
		and relativeTo == Minimap
		and math.abs(x - placedX) < 1
		and math.abs(y - placedY) < 1
end

local function FollowCursor()
	local scale = Minimap:GetEffectiveScale()
	local cursorX, cursorY = GetCursorPosition()
	local centerX, centerY = Minimap:GetCenter()
	ns.Settings.account.minimapAngle = math.deg(math.atan2(cursorY / scale - centerY, cursorX / scale - centerX)) % 360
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
		end
		Options.AddPageButton(root)
		root:CreateDivider()
		root:CreateTitle(L.OPTION_minimapTab)
		Options.AddChoices(root, "minimapTab")
	end)
end

--- Adds a line to the tooltip for each element with the totem in use and who assigned it. If
-- someone the player doesn't follow has assigned a different one, it is shown below.
local function AddMyTotems()
	local roster = Group.Live().roster
	for _, element in ipairs(Loadout.Order()) do
		local key, by = Loadout.Current(element)
		if key then
			local label = Widgets.TotemLabel(key)
			local source = L.TIP_PREFERENCE
			if by then
				source = by == roster.me and L.TIP_BY_YOU or L.TIP_BY:format(ns.Roster.ShortName(roster, by))
			end
			GameTooltip:AddDoubleLine(
				ns.Spells.IsKnown(key) and label or L.MENU_UNKNOWN:format(label),
				source,
				1,
				1,
				1,
				0.6,
				0.6,
				0.6
			)
		else
			GameTooltip:AddDoubleLine(
				("|T%s:16|t %s"):format(Widgets.EMPTY_ICON, L[element]),
				L.NOT_SET,
				0.6,
				0.6,
				0.6,
				0.6,
				0.6,
				0.6
			)
		end
		local asked, asker = Group.MyAssignment(element)
		if asked and asked ~= key then
			GameTooltip:AddLine(
				L.TIP_ASKED:format(ns.Roster.ShortName(roster, asker), Widgets.TotemLabel(asked)),
				1,
				0.7,
				0.2
			)
		end
	end
end

--- Updates the color of the icon.
local function CheckSoon()
	if checkScheduled or not Options.Get("minimapButton") then
		return
	end
	checkScheduled = true
	C_Timer.After(CHECK_DELAY, function()
		checkScheduled = false
		button.alert:SetVertexColor(unpack(ns.Colors.Get().alert))
		button.alert:SetShown(#Attention.Problems(Group.Shown()) > 0)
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
	icon:SetTexture(Widgets.LOGO_SMALL)
	icon:SetSize(18, 18)
	icon:SetPoint("CENTER")
	-- A tinted copy of the logo that covers the icon. It is anchored to the icon because other addons
	-- may move or resize it.
	local alert = button:CreateTexture(nil, "ARTWORK", nil, 1)
	button.alert = alert
	alert:SetTexture(Widgets.LOGO_SMALL)
	alert:SetDesaturated(true)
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
		if ns.isShaman then
			AddMyTotems()
			if ns.Trust.IsPaused() then
				GameTooltip:AddLine(L.PAUSED, 1, 0.5, 0.5)
			end
			GameTooltip:AddLine(" ")
		end
		local red, green, blue = unpack(ns.Colors.Get().text.high)
		for _, line in ipairs(Attention.Problems(Group.Shown())) do
			GameTooltip:AddLine(line, red, green, blue)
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
