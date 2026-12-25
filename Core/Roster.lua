local _, ns = ...

--- Reads the group roster.
--
-- Characters in WoW: Forever have a first name and a surname, and no realm. UnitName returns
-- them separately. The addon uses "First Surname" throughout, as Blizzard's interface does.

local Roster = {}
ns.Roster = Roster

Roster.LEADER, Roster.ASSISTANT, Roster.MEMBER = 2, 1, 0

--- Returns "First Surname", or nil if the client hasn't loaded that player's name yet.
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
	local isClassKnown = not issecretvalue(class)
	local role = UnitGroupRolesAssigned(unit)
	local member = {
		name = name,
		unit = unit,
		rank = rank,
		group = group,
		role = not issecretvalue(role) and role ~= "NONE" and role or nil,
		online = UnitIsConnected(unit) and true or false,
		class = isClassKnown and class or nil,
		isShaman = isClassKnown and class == "SHAMAN",
	}
	roster.members[name] = member
	if member.isShaman then
		roster.shamans[#roster.shamans + 1] = member
	end
end

--- Reads the current group. Returns a table with:
--   members   [name] = { name, unit, rank, group, role, online, class, isShaman }. `role` is "TANK",
--             "HEALER", "DAMAGER" or nil. `class` is a class token such as "PALADIN"
--   shamans   array of the members who are shamans, sorted by group and then name
--   me, inGroup, inRaid
--   isQueued  true in a battleground or any other group formed through a queue
--   isLoading true if a member was skipped because the client hasn't loaded their name
function Roster.Read()
	local roster = {
		members = {},
		shamans = {},
		me = Roster.UnitFullName("player"),
		inGroup = IsInGroup(),
		inRaid = IsInRaid(),
		isQueued = IsInGroup(LE_PARTY_CATEGORY_INSTANCE),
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

--- Returns the member who sent a message, or nil. The game writes senders as "First Surname" or
-- "First-Surname".
function Roster.Resolve(roster, sender)
	return roster.members[(sender:gsub("%-", " "))]
end

--- Returns the first name, or the full name if another member has the same first name.
function Roster.ShortName(roster, name)
	local first = name:match("^%S+")
	for other in pairs(roster.members) do
		if other ~= name and other:match("^%S+") == first then
			return name
		end
	end
	return first
end

--- True for the group leader, and for assistants in a raid.
function Roster.IsLeading(roster, name)
	local member = roster.members[name]
	if not member then
		return false
	end
	return member.rank == Roster.LEADER or roster.inRaid and member.rank == Roster.ASSISTANT
end

--- True if `editorName` may change `shamanName`'s totems. Shamans may change their own. The
-- leader, and assistants in a raid, may change anyone's.
function Roster.CanEdit(roster, editorName, shamanName)
	local editor, shaman = roster.members[editorName], roster.members[shamanName]
	if not editor or not shaman or not shaman.isShaman then
		return false
	end
	return editor == shaman or Roster.IsLeading(roster, editorName)
end
