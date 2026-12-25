local _, ns = ...

--- Sends addon messages to the group, and waits when the game is restricting them.
--
-- Each queued item is a function that builds its messages, called when the item is sent. A row
-- that changes several times while messages are blocked is therefore sent once, with its latest
-- contents.

local Transport = {}
ns.Transport = Transport

local Events = ns.Events

Transport.PREFIX = "TotemMoot"

Transport.SEND_INTERVAL = 0.5 -- seconds; leaves most of the shared bandwidth to other addons
local THROTTLE_DELAY = 1.1 -- seconds; the game allows about one message per second after an initial burst
local BLOCKED_DELAY = 10 -- seconds; used only if the game doesn't report the end of the restriction

local queue = {} -- array of { key, build, messages }
local blocked, failed = false, false
local timer -- identifies the scheduled call to Pump, or nil if there is none

local Pump

local function PumpAfter(delay)
	local token = {}
	timer = token -- replaces any call scheduled earlier
	C_Timer.After(delay, function()
		if timer == token then
			timer = nil
			Pump()
		end
	end)
end

local function OnRestrictionChanged()
	C_Timer.After(0, Pump)
end

local function SetBlocked(isBlocked)
	if blocked == isBlocked then
		return
	end
	blocked = isBlocked
	if blocked then
		Events.On("ADDON_RESTRICTION_STATE_CHANGED", OnRestrictionChanged)
	else
		Events.Off("ADDON_RESTRICTION_STATE_CHANGED", OnRestrictionChanged)
	end
	ns.Group.NotifyChanged()
end

--- Returns the messages of an item. If building them fails, the player sees the error and the item is
-- skipped, so that it doesn't block the others.
local function Build(item)
	local isBuilt, messages = xpcall(item.build, CallErrorHandler)
	return isBuilt and messages or {}
end

local function Channel()
	if IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then
		return "INSTANCE_CHAT"
	end
	return IsInRaid() and "RAID" or "PARTY"
end

function Pump()
	local Result = Enum.SendAddonMessageResult
	while queue[1] do
		local item = queue[1]
		if C_ChatInfo.InChatMessagingLockdown() then
			item.messages = nil
			SetBlocked(true)
			return PumpAfter(BLOCKED_DELAY)
		end

		item.messages = item.messages or Build(item)
		if not item.messages[1] then
			table.remove(queue, 1)
		else
			local result = C_ChatInfo.SendAddonMessage(Transport.PREFIX, item.messages[1], Channel())
			if result == Result.AddonMessageThrottle or result == Result.ChannelThrottle then
				return PumpAfter(THROTTLE_DELAY)
			elseif result == Result.AddOnMessageLockdown then
				item.messages = nil
				SetBlocked(true)
				return PumpAfter(BLOCKED_DELAY)
			end
			failed = result ~= Result.Success and result ~= Result.NotInGroup
			if failed or result == Result.NotInGroup then
				table.remove(queue, 1)
			else
				table.remove(item.messages, 1)
				SetBlocked(false)
				return PumpAfter(Transport.SEND_INTERVAL)
			end
		end
	end
	SetBlocked(false)
end

--- Queues the messages returned by `build()`, an array. If an item with the same key is already
-- waiting, it is reused.
function Transport.Send(key, build)
	local waiting
	for _, item in ipairs(queue) do
		if item.key == key then
			waiting = item
		end
	end
	if waiting then
		waiting.build, waiting.messages = build, nil
	else
		queue[#queue + 1] = { key = key, build = build }
	end
	if not timer then
		Pump()
	end
end

function Transport.Clear()
	queue = {}
	failed = false
	SetBlocked(false)
end

--- Returns "blocked" if messages are waiting for a restriction to end, "failed" if the last send
-- failed, or nil.
function Transport.Problem()
	return blocked and "blocked" or failed and "failed" or nil
end
