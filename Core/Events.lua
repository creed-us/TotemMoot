local _, ns = ...

--- Event dispatcher. The whole addon uses one event frame.
--
-- An event is registered only while it has a handler, so group events cost nothing while the
-- player is solo.

local Events = {}
ns.Events = Events

-- [event] = array of handlers. Arrays are replaced rather than modified, so a handler can
-- remove itself or another handler while the event is being dispatched.
local handlers = {}

local frame = CreateFrame("Frame")

frame:SetScript("OnEvent", function(_, event, ...)
	local list = handlers[event]
	if not list then
		return
	end
	for index = 1, #list do
		list[index](event, ...)
	end
end)

--- Calls `handler(event, ...)` each time `event` fires. Adding the same handler twice has no
-- effect.
function Events.On(event, handler)
	local list = handlers[event]
	local updated = {}

	for index = 1, list and #list or 0 do
		if list[index] == handler then
			return
		end
		updated[index] = list[index]
	end
	updated[#updated + 1] = handler
	handlers[event] = updated

	if not list then
		frame:RegisterEvent(event)
	end
end

--- Removes `handler` from `event`.
function Events.Off(event, handler)
	local list = handlers[event]
	if not list then
		return
	end

	local updated = {}
	for index = 1, #list do
		if list[index] ~= handler then
			updated[#updated + 1] = list[index]
		end
	end

	if #updated == 0 then
		handlers[event] = nil
		frame:UnregisterEvent(event)
	else
		handlers[event] = updated
	end
end
