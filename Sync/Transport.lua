local _, ns = ...

--- Sends addon messages to the group, waiting when the game won't take them.
--
-- The queue holds what to send, not the text. The text is made at the last moment, so a
-- row changed five times while messages were blocked is sent once, as it is now.

local Transport = {}
ns.Transport = Transport

local Events = ns.Events

Transport.PREFIX = "TotemMoot"

local THROTTLE_DELAY = 1.1 -- the game allows about one message per second after a burst
local BLOCKED_DELAY = 10 -- a fallback; normally the game tells us when a block ends

local queue = {} -- array of { key, build, messages }
local blocked, failed = false, false
local timerRunning = false

local Pump

local function PumpAfter(delay)
	if timerRunning then
		return
	end
	timerRunning = true
	C_Timer.After(delay, function()
		timerRunning = false
		Pump()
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

		item.messages = item.messages or item.build()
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
			end
		end
	end
	SetBlocked(false)
end

--- Sends the array of messages `build()` returns, as soon as possible. A waiting item with
-- the same key is reused.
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
	if not timerRunning then
		Pump()
	end
end

function Transport.Clear()
	queue = {}
	failed = false
	SetBlocked(false)
end

--- Why the latest changes haven't gone out: "blocked" (will be sent later), "failed", or
-- nil when all is well.
function Transport.Problem()
	return blocked and "blocked" or failed and "failed" or nil
end
