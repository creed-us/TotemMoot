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

local registered = {} -- array of hosts, the most recent last
local marks = {} -- array of { frame, mark }, for frames that haven't been marked yet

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

--- Creates a host. The window or panel must be created as its child. `close` is called when the player
-- presses B. When a panel closes, the D-pad returns to where it was before.
function Gamepad.NewHost(isPanel, close)
	local host = CreateFrame("Frame", nil, UIParent)
	host:SetAllPoints()
	host.isPanel = isPanel
	host.SmartNavigationCloseHandler = function() -- the game looks for this name
		close()
		return true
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
