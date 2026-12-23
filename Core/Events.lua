local _, ns = ...

--- One event frame for the whole addon.
--
-- A game event is only registered while something is listening for it, so a solo player
-- pays nothing for group features.

local Events = {}
ns.Events = Events

-- [event] = array of handlers. Arrays are replaced, never edited, so a handler can
-- unsubscribe itself (or others) while its event is being dispatched.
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

--- Calls `handler(event, ...)` whenever `event` fires. Adding the same handler twice has
-- no extra effect.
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

--- Stops calling `handler` for `event`.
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
