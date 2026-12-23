local _, ns = ...

--- Reads who is in the group.
--
-- Names on WoW: Forever are a first name and a surname, with no realm. UnitName returns
-- the two separately. We always use "First Surname", which is how Blizzard joins them.

local Roster = {}
ns.Roster = Roster

Roster.LEADER, Roster.ASSISTANT, Roster.MEMBER = 2, 1, 0

--- "First Surname", or nil while the client is still loading that player.
function Roster.UnitFullName(unit)
	local first, surname = UnitName(unit)
	if issecretvalue(first) or issecretvalue(surname) or not first or first == UNKNOWNOBJECT then
		return nil
	end
	if surname and surname ~= "" then
		return first .. " " .. surname
	end
	return first
end

local function Add(roster, unit, rank, group)
	local name = Roster.UnitFullName(unit)
	if not name then
		roster.isLoading = true
		return
	end
	local _, class = UnitClass(unit)
	local role = UnitGroupRolesAssigned(unit)
	local member = {
		name = name,
		rank = rank,
		group = group,
		role = not issecretvalue(role) and role ~= "NONE" and role or nil,
		online = UnitIsConnected(unit) and true or false,
		isShaman = not issecretvalue(class) and class == "SHAMAN",
	}
	roster.members[name] = member
	if member.isShaman then
		roster.shamans[#roster.shamans + 1] = member
	end
end

--- Takes a fresh look at the group. Returns:
--   members   [name] = { name, rank, group, role, online, isShaman }, where role is "TANK",
--             "HEALER", "DAMAGER" or nil
--   shamans   array of those who are shamans, by group and then name
--   me, inGroup, inRaid
--   isLoading true when someone was left out because the client doesn't have their name yet
function Roster.Read()
	local roster = {
		members = {},
		shamans = {},
		me = Roster.UnitFullName("player"),
		inGroup = IsInGroup(),
		inRaid = IsInRaid(),
	}
	if roster.inRaid then
		for index = 1, GetNumGroupMembers() do
			local _, rank, group = GetRaidRosterInfo(index)
			Add(roster, "raid" .. index, rank or Roster.MEMBER, group or 1)
		end
	elseif roster.inGroup then
		for index = 0, GetNumGroupMembers() - 1 do
			local unit = index == 0 and "player" or "party" .. index
			Add(roster, unit, UnitIsGroupLeader(unit) and Roster.LEADER or Roster.MEMBER, 1)
		end
	end
	table.sort(roster.shamans, function(a, b)
		if a.group ~= b.group then
			return a.group < b.group
		end
		return a.name < b.name
	end)
	return roster
end

--- The member a message came from, or nil. Senders can be written "First Surname" or
-- "First-Surname".
function Roster.Resolve(roster, sender)
	return roster.members[(sender:gsub("%-", " "))]
end

--- The first name, unless someone else in the group has the same one.
function Roster.ShortName(roster, name)
	local first = name:match("^%S+")
	for other in pairs(roster.members) do
		if other ~= name and other:match("^%S+") == first then
			return name
		end
	end
	return first
end

--- True for the leader, and in a raid also for assistants.
function Roster.IsLeading(roster, name)
	local member = roster.members[name]
	if not member then
		return false
	end
	return member.rank == Roster.LEADER or roster.inRaid and member.rank == Roster.ASSISTANT
end

--- Whether `editorName` may change `shamanName`'s totems: their own, or anyone's for the
-- leader and, in a raid, assistants.
function Roster.CanEdit(roster, editorName, shamanName)
	local editor, shaman = roster.members[editorName], roster.members[shamanName]
	if not editor or not shaman or not shaman.isShaman then
		return false
	end
	return editor == shaman or Roster.IsLeading(roster, editorName)
end
