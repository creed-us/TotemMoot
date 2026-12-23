local _, ns = ...

--- Finds problems with the assignments: recommended totems that nobody is assigned, and the
-- warnings on the raid board. The ready check reminder and the minimap button show the result.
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
	if encounter and group.roster.inRaid
		and (kind == "none" or encounter.zone.instance == instance) then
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
	local missing = ns.Suggest.Missing(encounter, group.roster, group.plan, group.known, essentialsOnly)
	if #missing > 0 then
		lines[1] = essentialsOnly and L.MISSING_ESSENTIALS
			or encounter and L.MISSING_FOR:format(encounter.name) or L.MISSING
	end
	for _, entry in ipairs(missing) do
		local text = Widgets.TotemLabel(entry.key)
		lines[#lines + 1] = #entry.groups > 0
			and L.FILL_IN_GROUPS:format(text, table.concat(entry.groups, ", ")) or text
	end
	return lines
end

--- Returns a line with the number of warnings, or nil if there are none. If `isIncluded` is
-- given, only the rows of shamans for whom it returns true are counted.
function Attention.Warnings(group, isIncluded)
	local encounter = CurrentEncounter(group)
	local found = ns.Conflicts.Find(group.roster.shamans, group.plan, group.known,
		encounter and encounter.avoid)
	local count = 0
	for name, slots in pairs(found) do
		if not isIncluded or isIncluded(name) then
			for _ in pairs(slots) do
				count = count + 1
			end
		end
	end
	if count == 0 then
		return nil
	end
	return count == 1 and L.WARNINGS_ONE or L.WARNINGS:format(count)
end
