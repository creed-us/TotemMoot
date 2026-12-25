local _, ns = ...

--- Whispers their totems to shamans who don't have the addon.
--
-- These rules keep it from becoming spam:
--   * Only the leader and assistants can do it, and only by clicking a button.
--   * A shaman gets a whisper only if their totems have changed since the last one.
--   * After whispers have been sent, nobody in the group can send more for a minute.
--
-- The client that sends whispers tells the others who got one, so the last two rules also apply when
-- there are several assistants.

local Whispers = {}
ns.Whispers = Whispers

local L = ns.L
local Group, Roster, Totems = ns.Group, ns.Roster, ns.Totems

local COOLDOWN = 60 -- seconds

--- Returns the saved data: `told`, [shaman] = the totems in their last whisper, and `toldAt`, the time
-- of the last whispers.
local function Saved()
	return ns.Settings.character.group
end

--- Returns the names of a shaman's assigned totems, or nil if there are none.
local function TotemNames(shaman)
	local names = {}
	for _, element in ipairs(Totems.ELEMENTS) do
		local key = Group.Live().plan:Totem(shaman, element)
		names[#names + 1] = key and ns.Widgets.TotemName(key)
	end
	return names[1] and table.concat(names, ", ")
end

--- True if the player may send whispers and there is a shaman without the addon.
function Whispers.IsAvailable()
	local group = Group.Live()
	if Group.IsPreview() or not Roster.IsLeading(group.roster, group.roster.me) or ns.Attention.IsIgnored(group) then
		return false
	end
	for _, shaman in ipairs(group.roster.shamans) do
		if shaman.online and Group.LacksAddon(shaman.name) then
			return true
		end
	end
	return false
end

--- Returns the whispers to send, as an array of { name, totems }. `totems` is nil if the shaman no
-- longer has any.
function Whispers.Pending()
	local pending = {}
	for _, shaman in ipairs(Group.Live().roster.shamans) do
		local totems = TotemNames(shaman.name)
		if shaman.online and Group.LacksAddon(shaman.name) and totems ~= Saved().told[shaman.name] then
			pending[#pending + 1] = { name = shaman.name, totems = totems }
		end
	end
	return pending
end

--- Returns why whispers can't be sent now, or nil if they can:
--   "combat"
--   "blocked"  the game doesn't allow chat messages
--   "wait"     the last ones were sent less than a minute ago. The second value is the number of
--              seconds left
--   "told"     nothing has changed since the last ones
--   "nothing"  no shaman without the addon has been assigned a totem
function Whispers.Problem()
	local left = Saved().toldAt + COOLDOWN - GetServerTime()
	if InCombatLockdown() then
		return "combat"
	elseif C_ChatInfo.InChatMessagingLockdown() then
		return "blocked"
	elseif left > 0 then
		return "wait", left
	elseif #Whispers.Pending() == 0 then
		return next(Saved().told) and "told" or "nothing"
	end
	return nil
end

--- Sends the whispers.
function Whispers.Send()
	if not Whispers.IsAvailable() or Whispers.Problem() then
		return
	end
	local names = {}
	for index, whisper in ipairs(Whispers.Pending()) do
		local text = whisper.totems and L.WHISPER_TOTEMS:format(whisper.totems) or L.WHISPER_NONE
		C_ChatInfo.SendChatMessage(text, "WHISPER", nil, whisper.name)
		names[index] = whisper.name
	end
	Whispers.OnSent(names)
	ns.Transport.Send("whispered", function()
		return ns.Codec.EncodeWhispered(names)
	end)
	Group.NotifyChanged()
end

--- Records that these shamans have just been told their totems, by this client or another one.
function Whispers.OnSent(names)
	Saved().toldAt = GetServerTime()
	for _, name in ipairs(names) do
		Saved().told[name] = TotemNames(name)
	end
end

--- Forgets what a shaman was told, or everything if `name` is left out.
function Whispers.Forget(name)
	if name then
		Saved().told[name] = nil
	else
		Saved().told = {}
	end
end
