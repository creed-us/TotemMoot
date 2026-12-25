local _, ns = ...

--- Checks whether a recommended totem is assigned. This file makes no game calls.

local Coverage = {}
ns.Coverage = Coverage

local Totems = ns.Totems

--- `keys` is a list of alternatives. `roster`, `plan` and `known` are described at
-- Group.Shown(). `covers` is optional; see Covers.Find.
--
-- Returns { state, by, open, cover }:
--   state  "covered", "partial" (some raid groups lack it) or "missing"
--   by     array of { shaman, key } for each shaman who has it assigned and can cast it
--   open   sorted array of the raid groups that lack it. Groups with nobody online are left out
--   cover  the Paladin or Hunter who covers it, or nil
--
-- A raid-wide totem covers every group. Other totems cover only the shaman's own group. Offline
-- shamans, and shamans who haven't learned the totem, are not counted.
function Coverage.Check(keys, roster, plan, known, covers)
	local cover = covers and covers[keys[1]]
	local by, coveredGroups, isRaidWide = {}, {}, cover ~= nil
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
			if member.online and not coveredGroups[member.group] and not seen[member.group] then
				seen[member.group] = true
				open[#open + 1] = member.group
			end
		end
		table.sort(open)
	end

	local state = #by == 0 and not cover and "missing" or #open > 0 and "partial" or "covered"
	return { state = state, by = by, open = open, cover = cover }
end

--- Narrows a result from Coverage.Check to one raid group. `state` is "covered" or "missing".
function Coverage.InGroup(coverage, group)
	local by = {}
	for _, entry in ipairs(coverage.by) do
		if entry.shaman.group == group then
			by[#by + 1] = entry
		end
	end
	return { state = #by > 0 and "covered" or "missing", by = by, open = {} }
end
