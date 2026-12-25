local _, ns = ...

--- Finds problems with the assignments: recommended totems that nobody is assigned, and the
-- warnings on the Moot Board. The ready check reminder, the minimap button and the chime use it.
--
-- `group` is Group.Live() or Group.Shown().

local Attention = {}
ns.Attention = Attention

local L = ns.L
local Group, Widgets = ns.Group, ns.Widgets

--- True in a group whose assignments the player ignores.
function Attention.IsIgnored(group)
	return ns.Options.Get("ignoreQueued") and group.roster.isQueued
end

--- Returns the selected encounter. For the real group, returns nil if it isn't a raid or if it is
-- in an instance other than the encounter's.
local function CurrentEncounter(group)
	if group ~= Group.Live() then
		return ns.EncounterStrip.Selected() -- the example raid has one of its own
	end
	local encounter = ns.Encounters.byId[ns.Settings.account.encounter]
	local _, kind, _, _, _, _, _, instance = GetInstanceInfo()
	if encounter and group.roster.inRaid and (kind == "none" or encounter.zone.instance == instance) then
		return encounter
	end
	return nil
end

--- Returns an array of lines naming the totems that a raid lacks and a shaman in it could provide.
-- If `essentialsOnly` is true, only basic totems are listed. Otherwise, the list has all totems
-- recommended for the selected encounter.
function Attention.Missing(group, essentialsOnly)
	local lines = {}
	if not group.roster.inRaid then
		return lines
	end
	local encounter = CurrentEncounter(group)
	local covers = ns.Covers.Find(group, encounter)
	local missing = ns.Suggest.Missing(encounter, group.roster, group.plan, group.known, essentialsOnly, covers)
	if #missing > 0 then
		lines[1] = essentialsOnly and L.MISSING_ESSENTIALS
			or encounter and L.MISSING_FOR:format(encounter.name)
			or L.MISSING
	end
	for _, entry in ipairs(missing) do
		local text = Widgets.TotemLabel(entry.key)
		lines[#lines + 1] = #entry.groups > 0 and L.FILL_IN_GROUPS:format(text, Widgets.GroupList(entry.groups)) or text
	end
	return lines
end

--- Returns a line with the number of warnings. Returns nil if there are none, or if all of them are of
-- low severity. If `isIncluded` is given, only the rows of shamans for whom it returns true are
-- counted.
function Attention.Warnings(group, isIncluded)
	local encounter = CurrentEncounter(group)
	local found = ns.Conflicts.Find(
		group.roster.shamans,
		group.plan,
		group.known,
		encounter and encounter.avoid,
		ns.Covers.Find(group, encounter)
	)
	local count, isImportant = 0, false
	for name, slots in pairs(found) do
		if not isIncluded or isIncluded(name) then
			for _, problem in pairs(slots) do
				count = count + 1
				isImportant = isImportant or problem.severity ~= "low"
			end
		end
	end
	if not isImportant then
		return nil
	end
	return count == 1 and L.WARNINGS_ONE or L.WARNINGS:format(count)
end

--- Returns the problems that the player can fix, as an array of lines. The leader and assistants
-- get missing basic totems and all warnings. Other shamans get the warnings on their own totems.
function Attention.Problems(group)
	local roster = group.roster
	if not roster.inGroup or Attention.IsIgnored(group) then
		return {}
	end
	local lines = ns.Roster.IsLeading(roster, roster.me) and Attention.Missing(group, true) or {}
	lines[#lines + 1] = Attention.Warnings(group, function(name)
		return ns.Roster.CanEdit(roster, roster.me, name)
	end)
	return lines
end
