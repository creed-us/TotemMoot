local _, ns = ...

--- The minimap button. Off by default. Left-click opens the window on the tab the player
-- chose, and right-click is where they choose it.
--
-- Addons that gather minimap buttons, such as EllesmereUI, look for them at login. So ours
-- is always created then, hidden if it's off. Those addons also move buttons into their own
-- row or menu, and from then on we leave its position alone.

local L = ns.L
local Options, Widgets = ns.Options, ns.Widgets

local MinimapButton = {}
ns.MinimapButton = MinimapButton

local EDGE_GAP = 5 -- from the edge of the map to the middle of the button

local button
local placedX, placedY

--- Where the button goes for an angle in degrees, counterclockwise from the right, as an
-- offset from the middle of the map.
function MinimapButton.Offset(angle, halfWidth, halfHeight, isRound)
	local x, y = math.cos(math.rad(angle)), math.sin(math.rad(angle))
	if not isRound then
		-- Push the point out from the circle to the square around it.
		local reach = math.max(math.abs(x), math.abs(y))
		x, y = x / reach, y / reach
	end
	return x * (halfWidth + EDGE_GAP), y * (halfHeight + EDGE_GAP)
end

local function Place()
	-- Addons that reshape the minimap define GetMinimapShape. It's an old convention between
	-- addons, not part of the game.
	local isRound = not GetMinimapShape or GetMinimapShape() == "ROUND"
	placedX, placedY = MinimapButton.Offset(ns.Settings.account.minimapAngle,
		Minimap:GetWidth() / 2, Minimap:GetHeight() / 2, isRound)
	button:ClearAllPoints()
	button:SetPoint("CENTER", Minimap, "CENTER", placedX, placedY)
end

--- False once another addon has put the button somewhere else.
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
		root:CreateTitle(L.OPTION_minimapTab)
		Options.AddChoices(root, "minimapTab")
	end)
end

local function Create()
	button = CreateFrame("Button", "TotemMootMinimapButton", Minimap)
	button:SetSize(31, 31)
	button:SetFrameStrata("MEDIUM")
	button:SetFrameLevel(8) -- above the map's own border
	button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

	local background = button:CreateTexture(nil, "BACKGROUND")
	background:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
	background:SetSize(24, 24)
	background:SetPoint("CENTER")
	local icon = button:CreateTexture(nil, "ARTWORK")
	button.icon = icon -- the name other addons expect, to restyle it
	icon:SetTexture(Widgets.LOGO)
	icon:SetSize(18, 18)
	icon:SetPoint("CENTER")
	local border = button:CreateTexture(nil, "OVERLAY")
	border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder") -- the ring fills its top left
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
		GameTooltip:AddLine(L.TIP_MINIMAP)
	end)

	button:RegisterForDrag("LeftButton")
	button:SetScript("OnDragStart", function(self)
		GameTooltip:Hide()
		self:LockHighlight()
		self:SetScript("OnUpdate", FollowCursor) -- only while dragging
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
	-- Not SetShown: addons that gather buttons watch for calls to Show and Hide.
	if enabled then
		button:Show()
	else
		button:Hide()
	end
end

--- Call at login, when other addons have finished shaping the minimap.
function MinimapButton.Start()
	Create()
	Refresh(Options.Get("minimapButton"))
	Options.OnChange("minimapButton", Refresh)
end
