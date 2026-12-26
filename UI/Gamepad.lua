local _, ns = ...

--- Controller support. The D-pad only reaches frames that are registered with the game.
--
-- What is registered is not the window itself but its host, a frame around it that is never hidden.
-- When a registered frame is hidden, the game runs code that addons may not run in combat.
--
-- Registering isn't allowed in combat either. When combat starts, all hosts are unregistered and the
-- D-pad goes back to the game. A window gets it again the next time the player opens it.

local Gamepad = {}
ns.Gamepad = Gamepad

local Events = ns.Events

local SCROLL_MARGIN = 44 -- keeps the line above or below in view too, also in the next raid group

local registered = {} -- array of hosts, the most recent last
local marks = {} -- array of { frame, mark }, for frames that haven't been marked yet
local targets = setmetatable({}, { __mode = "k" }) -- [frame] = { [direction] = what the game was told }

--- True while the game shows its interface for controllers.
function Gamepad.IsOn()
	return InputUtil.IsGamepadUIEnabled()
end

local function IsAllowed()
	return Gamepad.IsOn() and not C_RestrictedActions.IsAddOnRestrictionActive(Enum.AddOnRestrictionType.Combat)
end

local function SetMarks()
	for _, entry in ipairs(marks) do
		entry.mark(entry.frame)
	end
	wipe(marks)
end

local function AddMark(frame, mark)
	marks[#marks + 1] = { frame = frame, mark = mark }
	if #registered > 0 and IsAllowed() then
		SetMarks()
	end
end

--- Makes the D-pad skip a frame and everything in it.
function Gamepad.Skip(frame)
	AddMark(frame, function()
		SmartNavigation_MarkFrameIgnored(frame)
	end)
end

--- Makes the D-pad stop at a frame that isn't a button, so that its tooltip can be read.
function Gamepad.StopAt(frame)
	AddMark(frame, function()
		SmartNavigation_MarkFrameFocusable(frame)
	end)
end

-------------------------------------------------------------------------------
-- Lines of buttons
-------------------------------------------------------------------------------

-- The game moves the D-pad to the button with the nearest center that is roughly in the direction pressed. Where
-- wide and narrow buttons are close together, that one is often in another line. A host can therefore have a
-- function that returns its lines of buttons, and the game is told where each direction leads.
--
-- The lines are in order from top to bottom. Each is an array of frames from left to right. Frames that aren't
-- visible are left out. A line can also have these fields:
--
--   scroll          the scroll frame it is in
--   sameColumnOnly  true if the D-pad passes over the line unless one of its buttons is right above or below
--   right           the frame to the right of the last one, if that is in another line

--- Returns the lines with visible frames only.
local function VisibleLines(host)
	local lines = {}
	for _, all in ipairs(host.getLines()) do
		local line = { scroll = all.scroll, sameColumnOnly = all.sameColumnOnly, right = all.right }
		for _, frame in ipairs(all) do
			if frame:IsVisible() and frame:GetLeft() then
				line[#line + 1] = frame
			end
		end
		if #line > 0 then
			lines[#lines + 1] = line
		end
	end
	return lines
end

--- Returns the frame in a line that is above or below most of `button`. If there is none, returns the one closest
-- to being so, or nil if the line is only for the same column.
local function InLine(line, button)
	local found, most
	for _, frame in ipairs(line) do
		-- The width that both have in common. If it is negative, it is the gap between them.
		local shared = math.min(frame:GetRight(), button:GetRight()) - math.max(frame:GetLeft(), button:GetLeft())
		if not most or shared > most then
			found, most = frame, shared
		end
	end
	return (most > 0 or not line.sameColumnOnly) and found or nil
end

--- Tells the game where a direction leads from a frame. If `target` is true, the D-pad stays there.
local function SetTarget(frame, direction, target)
	targets[frame] = targets[frame] or {}
	if targets[frame][direction] ~= target then
		targets[frame][direction] = target
		SmartNavigation_AddJumpNavigationOverride(frame, SMART_NAV_INPUT_DIRECTION[direction], target)
	end
end

--- Tells the game where all directions lead from a button. Returns the button's line, or nil if it isn't in one.
local function SetTargets(host, button)
	local lines = VisibleLines(host)
	local row, column
	for index, line in ipairs(lines) do
		for position, frame in ipairs(line) do
			if frame == button then
				row, column = index, position
			end
		end
	end
	if not row then
		return nil
	end
	local function Find(step)
		local index, found = row + step, nil
		while lines[index] and not found do
			found = InLine(lines[index], button)
			index = index + step
		end
		return found or true
	end
	local line = lines[row]
	SetTarget(button, "UP", Find(-1))
	SetTarget(button, "DOWN", Find(1))
	SetTarget(button, "LEFT", line[column - 1] or true)
	SetTarget(button, "RIGHT", line[column + 1] or line.right or true)
	return line
end

--- The game only scrolls when it chooses the button itself.
local function ScrollIntoView(scroll, button)
	local above = button:GetTop() + SCROLL_MARGIN - scroll:GetTop()
	local below = scroll:GetBottom() + SCROLL_MARGIN - button:GetBottom()
	if above > 0 or below > 0 then
		scroll:UpdateScrollChildRect() -- the height of the list may just have changed
		local offset = scroll:GetVerticalScroll() + (above > 0 and -above or below)
		scroll:SetVerticalScroll(math.max(0, math.min(offset, scroll:GetVerticalScrollRange())))
	end
end

--- Call this after buttons were shown, hidden or moved.
function Gamepad.Update()
	if IsAllowed() then
		for _, host in ipairs(registered) do
			if host.getLines and host.current then
				SetTargets(host, host.current)
			end
		end
	end
end

-------------------------------------------------------------------------------
-- Hosts
-------------------------------------------------------------------------------

--- Creates a host. The window or panel must be created as its child. `close` is called when the player
-- presses B. When a panel closes, the D-pad returns to where it was before. `getLines` is optional, and returns the
-- lines of buttons.
function Gamepad.NewHost(isPanel, close, getLines)
	local host = CreateFrame("Frame", nil, UIParent)
	host:SetAllPoints()
	host.isPanel = isPanel
	host.getLines = getLines
	-- The game looks for these two names.
	host.SmartNavigationCloseHandler = function()
		close()
		return true
	end
	host.SmartNavigationOnSelect = function(_, button)
		host.current = button
		if getLines and IsAllowed() then
			local line = SetTargets(host, button)
			if line and line.scroll then
				ScrollIntoView(line.scroll, button)
			end
		end
	end
	return host
end

local function OnRestrictionChanged(_, kind, state)
	if kind == Enum.AddOnRestrictionType.Combat and state == Enum.AddOnRestrictionState.Activating then
		for index = #registered, 1, -1 do
			Gamepad.Release(registered[index])
		end
	end
end

--- The game forgets all registered frames when the player changes to or from a controller.
local function OnInterfaceChanged()
	wipe(registered)
end

--- Moves the D-pad to a button. Does nothing if the host isn't registered.
function Gamepad.Select(host, button)
	if button and tContains(registered, host) then
		SmartNavigation:SetTargetButtonForFrame(host, button)
	end
end

--- Gives the D-pad to a host. It starts at `button`, or at a button the game chooses. Returns true if
-- the host didn't have the D-pad before and has it now.
function Gamepad.Focus(host, button)
	if not IsAllowed() or tContains(registered, host) then
		return false
	end
	Events.On("ADDON_RESTRICTION_STATE_CHANGED", OnRestrictionChanged)
	Events.On("INPUT_DEVICE_INTERFACE_TRANSITION", OnInterfaceChanged)
	SetMarks()
	registered[#registered + 1] = host
	local manager = GamepadMode.FrameControlsManager
	if host.isPanel then
		manager:HandlePopupShown(host)
	else
		manager:FrameShown(host)
	end
	Gamepad.Select(host, button)
	return true
end

--- Takes the D-pad away from a host. Does nothing if the host isn't registered.
function Gamepad.Release(host)
	for index, other in ipairs(registered) do
		if other == host then
			table.remove(registered, index)
			local manager = GamepadMode.FrameControlsManager
			if host.isPanel then
				manager:HandlePopupHide(host)
			else
				manager:FrameHidden(host)
			end
			SmartNavigation:RemovePanelInfo(host)
			return
		end
	end
end
