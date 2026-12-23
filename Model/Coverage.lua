local _, ns = ...

--- Works out whether a recommended totem is assigned, and to whom. No game calls.

local Coverage = {}
ns.Coverage = Coverage

local Totems = ns.Totems

--- `keys` is a list of alternatives. `roster`, `plan` and `known` are as in Group.Shown().
--
-- Returns { state, by, open }:
--   state  "covered", "partial" (some raid groups lack it) or "missing"
--   by     array of { shaman, key }: who has it assigned and can cast it
--   open   sorted array of the raid groups without it
--
-- One raid-wide totem covers everyone. The others cover only their shaman's own group.
-- Shamans who are offline, or are known not to have the totem, don't count.
function Coverage.Check(keys, roster, plan, known)
	local by, coveredGroups, isRaidWide = {}, {}, false
	for _, shaman in ipairs(roster.shamans) do
		for _, key in ipairs(keys) do
			local totem = Totems.byKey[key]
			local isKnown = not known[shaman.name] or known[shaman.name][key]
			if shaman.online and isKnown and plan:Totem(shaman.name, totem.element) == key then
				by[#by + 1] = { shaman = shaman, key = key }
				coveredGroups[shaman.group] = true
				isRaidWide = isRaidWide or totem.reach == "raid"
			end
		end
	end

	local open, seen = {}, {}
	if not isRaidWide then
		for _, member in pairs(roster.members) do
			if not coveredGroups[member.group] and not seen[member.group] then
				seen[member.group] = true
				open[#open + 1] = member.group
			end
		end
		table.sort(open)
	end

	local state = #by == 0 and "missing" or #open > 0 and "partial" or "covered"
	return { state = state, by = by, open = open }
end

--- The same for one raid group: "covered" or "missing", and only that group's shamans.
function Coverage.InGroup(coverage, group)
	local by = {}
	for _, entry in ipairs(coverage.by) do
		if entry.shaman.group == group then
			by[#by + 1] = entry
		end
	end
	return { state = #by > 0 and "covered" or "missing", by = by, open = {} }
end
