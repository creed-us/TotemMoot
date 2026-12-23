local _, ns = ...

--- Finds assignments that waste a totem. No game calls.

local Conflicts = {}
ns.Conflicts = Conflicts

local Totems = ns.Totems

-- When a cell has several problems, the first of these is the one shown.
local PRIORITY = { unknown = 1, avoid = 2, duplicate = 3, exclusive = 4 }

--- Returns 1 if this totem had no problem until now, otherwise 0.
local function Mark(found, name, element, problem)
	found[name] = found[name] or {}
	local current = found[name][element]
	if not current or PRIORITY[problem.kind] < PRIORITY[current.kind] then
		found[name][element] = problem
	end
	return current and 0 or 1
end

--- Whether some players could be covered by both totems.
local function Overlap(a, b)
	return a.shaman.group == b.shaman.group or a.totem.reach == "raid" and b.totem.reach == "raid"
end

local function Excludes(a, b)
	return a.excludes ~= nil and a.excludes[b.key] or b.excludes ~= nil and b.excludes[a.key] or false
end

--- `shamans` is an array of { name, group }. `known[name]` is a set of totem keys, or nil
-- when we don't know what that shaman has learned. `avoid` is an optional set of totem keys
-- that do harm on the chosen encounter.
--
-- Returns found[name][element] = { kind, other = the other shaman, totem = their totem },
-- and the number of totems with a problem. Kinds:
--   unknown    the shaman hasn't learned it
--   avoid      it does harm on this encounter
--   duplicate  another shaman's copy covers the same players
--   exclusive  the two replace each other, so only the last one placed works
function Conflicts.Find(shamans, assignments, known, avoid)
	local found, count, placed = {}, 0, {}

	for _, shaman in ipairs(shamans) do
		for _, element in ipairs(Totems.ELEMENTS) do
			local key = assignments:Totem(shaman.name, element)
			if key then
				placed[#placed + 1] = { shaman = shaman, element = element, totem = Totems.byKey[key] }
				if known[shaman.name] and not known[shaman.name][key] then
					count = count + Mark(found, shaman.name, element, { kind = "unknown" })
				end
				if avoid and avoid[key] then
					count = count + Mark(found, shaman.name, element, { kind = "avoid" })
				end
			end
		end
	end

	for i = 1, #placed do
		for j = i + 1, #placed do
			local a, b = placed[i], placed[j]
			local kind
			if a.totem == b.totem then
				kind = a.totem.shared and "duplicate"
			elseif Excludes(a.totem, b.totem) then
				kind = "exclusive" -- one shaman's own Fire and Air totems can clash this way too
			end
			if kind and Overlap(a, b) then
				count = count
					+ Mark(found, a.shaman.name, a.element, { kind = kind, other = b.shaman.name, totem = b.totem.key })
					+ Mark(found, b.shaman.name, b.element, { kind = kind, other = a.shaman.name, totem = a.totem.key })
			end
		end
	end
	return found, count
end
