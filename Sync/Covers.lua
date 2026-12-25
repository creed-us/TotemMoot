local _, ns = ...

--- Marks that a Paladin or Hunter covers a resistance on an encounter, so that no shaman has to.
--
-- A Paladin's resistance aura and a Hunter's Aspect of the Wild reach the whole raid, give as much
-- resistance as the totem and don't stack with it. The addon can't detect in time that a player will use one.
-- It can only read buffs out of combat, and players often switch just before the pull. The leader and
-- assistants therefore set the marks themselves.
--
-- `covers` in the data from Group.Shown() is a second Assignments table, because marks are merged by the same rules as
-- the plan. An encounter ID takes the place of the shaman, a totem key that of the element, and the
-- player's name that of the totem:
--
--   covers.rows[3343].fireresist = { totem = "Bran Holt", by = editor, at = server time }
--
-- Marks are shared like rows; see Sync/Group.lua. They are accepted only from the leader and assistants, and
-- saved until the player leaves the group.

local Covers = {}
ns.Covers = Covers

local Assignments, Codec, Group = ns.Assignments, ns.Codec, ns.Group
local Roster, Totems, Transport = ns.Roster, ns.Totems, ns.Transport

local pendingShares = {} -- [encounter ID] = { firmUntil } for each scheduled share
local agreed = Assignments.New() -- for encounters with unsent changes, the marks as the rest of the group has them

--- True if the player may set marks.
function Covers.CanSet(group)
	return Roster.IsLeading(group.roster, group.roster.me)
end

--- Returns the players who cover a totem on this encounter, as [totem key] = member. A mark counts only
-- while the player is in the group and online. A player can keep up one of these buffs, so only their latest
-- mark counts. Returns an empty table if `encounter` is nil.
function Covers.Find(group, encounter)
	local found, latest = {}, {}
	for key, cell in pairs(encounter and group.covers.rows[encounter.id] or {}) do
		local member, totem = group.roster.members[cell.totem], Totems.byKey[key]
		if member and member.online and totem and totem.coveredBy and totem.coveredBy.class == member.class then
			local other = latest[member.name]
			if not other or Assignments.IsNewer(cell, other.cell) then
				if other then
					found[other.key] = nil
				end
				latest[member.name] = { key = key, cell = cell }
				found[key] = member
			end
		end
	end
	return found
end

--- Returns the online members who could cover this totem, sorted by group and then name.
function Covers.Candidates(group, key)
	local list, coveredBy = {}, Totems.byKey[key].coveredBy
	for _, member in pairs(coveredBy and group.roster.members or {}) do
		if member.online and member.class == coveredBy.class then
			list[#list + 1] = member
		end
	end
	table.sort(list, function(a, b)
		if a.group ~= b.group then
			return a.group < b.group
		end
		return a.name < b.name
	end)
	return list
end

-------------------------------------------------------------------------------
-- Sending
-------------------------------------------------------------------------------

--- Queues the marks of an encounter. The message is built when it is sent, so it has the latest changes.
local function Send(id)
	Transport.Send("covers " .. id, function()
		local group = Group.Live()
		local marks = group.covers.rows[id]
		if not marks then
			return {}
		elseif Covers.CanSet(group) then
			agreed.rows[id] = nil
			return Codec.EncodeCovers(id, marks)
		end
		-- The player lost their rank while the change was queued, so it can't be shared.
		if agreed.rows[id] then
			group.covers.rows[id], agreed.rows[id] = agreed.rows[id], nil
			Group.RequestPlan()
			Group.NotifyChanged()
		end
		return {}
	end)
end

--- Does the same for an encounter's marks as ScheduleShare in Sync/Group.lua does for a row.
local function ScheduleShare(id, delay, firmFor)
	if pendingShares[id] and not firmFor or not Covers.CanSet(Group.Live()) then
		return
	end
	local share = { firmUntil = GetTime() + (firmFor or 0) }
	pendingShares[id] = share
	C_Timer.After(delay, function()
		if pendingShares[id] == share then
			pendingShares[id] = nil
			Send(id)
		end
	end)
end

--- Schedules a share of all marks after `delay` seconds, if the player may set them.
function Covers.ShareAll(delay, firmFor)
	for id in pairs(Group.Live().covers.rows) do
		ScheduleShare(id, delay, firmFor)
		delay = delay + Transport.SEND_INTERVAL
	end
end

--- Marks the member `name` as covering a totem on an encounter, or nobody if `name` is nil. Their mark for
-- another totem on the same encounter is removed.
function Covers.Set(encounter, key, name)
	local group, id = Group.Shown(), encounter.id
	if not Covers.CanSet(group) then
		return
	end
	local me, now = group.roster.me, GetServerTime()
	local before = {}
	for other, cell in pairs(group.covers.rows[id] or {}) do
		before[other] = cell
	end
	local changed = group.covers:Set(id, key, name, me, now)
	for other, cell in pairs(before) do
		if name and other ~= key and cell.totem == name then
			changed = group.covers:Set(id, other, nil, me, now) or changed
		end
	end
	if not changed then
		return
	end
	if group == Group.Live() then
		agreed.rows[id] = agreed.rows[id] or before
		Send(id)
	end
	Group.NotifyChanged()
end

-------------------------------------------------------------------------------
-- Receiving
-------------------------------------------------------------------------------

--- Merges marks received from a member who may set them. Returns true if any of them changed.
function Covers.OnReceived(message)
	local covers, id = Group.Live().covers, message.encounter
	if not ns.Encounters.byId[id] then
		return false -- the sender has a newer version
	end
	local changed, senderIsBehind = false, false
	for key, cell in pairs(message.marks) do
		if Group.IsTimeValid(cell.at) then
			if agreed.rows[id] then
				agreed:Merge(id, key, cell)
			end
			if covers:Merge(id, key, cell) then
				changed = true
			elseif Assignments.IsNewer(covers:Cell(id, key), cell) then
				senderIsBehind = true
			end
		end
	end
	for key in pairs(covers.rows[id] or {}) do
		senderIsBehind = senderIsBehind or message.marks[key] == nil
	end

	local share = pendingShares[id]
	if senderIsBehind then
		ScheduleShare(id, 1 + math.random() * 2)
	elseif share and GetTime() >= share.firmUntil then
		pendingShares[id] = nil -- the sender has just shared everything known about this encounter
	end
	return changed
end

--- Restores the saved marks. Call once, before the group is read.
function Covers.Restore(saved)
	Group.Live().covers = Assignments.New(saved.covers)
	agreed = Assignments.New(saved.agreedCovers)
end

--- Sends the changes that were still queued when the interface was reloaded.
function Covers.SendUnsent()
	for id in pairs(agreed.rows) do
		Send(id)
	end
end

--- Discards all marks of the real group.
function Covers.Forget()
	Group.Live().covers:Clear()
	agreed:Clear()
	pendingShares = {}
end
