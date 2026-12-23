local _, ns = ...

--- Finds clashing and wasted assignments. This file makes no game calls.

local Conflicts = {}
ns.Conflicts = Conflicts

local Totems = ns.Totems

-- If a slot has more than one problem, the one with the lowest number is reported.
local PRIORITY = { unknown = 1, avoid = 2, duplicate = 3, exclusive = 4 }

--- Records a problem. Returns 1 if the slot had none before, otherwise 0.
local function Mark(found, name, element, problem)
	found[name] = found[name] or {}
	local current = found[name][element]
	if not current or PRIORITY[problem.kind] < PRIORITY[current.kind] then
		found[name][element] = problem
	end
	return current and 0 or 1
end

--- True if some players are within reach of both totems.
local function Overlap(a, b)
	return a.shaman.group == b.shaman.group or a.totem.reach == "raid" and b.totem.reach == "raid"
end

local function Excludes(a, b)
	return a.excludes ~= nil and a.excludes[b.key] or b.excludes ~= nil and b.excludes[a.key] or false
end

--- Finds the problems in a plan.
--
--   shamans  array of { name, group, online }
--   known    [name] = set of totem keys, or nil if that shaman's totems aren't known
--   avoid    optional set of totem keys to avoid on the selected encounter
--
-- Returns two values: found[name][element] = { kind, other = the other shaman, totem = their
-- totem }, and the number of slots with a problem. Kinds:
--   unknown    the shaman hasn't learned the totem
--   avoid      the totem makes this encounter harder
--   duplicate  another shaman's copy already covers the same players
--   exclusive  the two totems overwrite each other
function Conflicts.Find(shamans, assignments, known, avoid)
	local found, count = {}, 0
	local placed = {} -- totems that can take effect; leaves out offline shamans and totems they haven't learned

	for _, shaman in ipairs(shamans) do
		for _, element in ipairs(Totems.ELEMENTS) do
			local key = assignments:Totem(shaman.name, element)
			if key then
				if known[shaman.name] and not known[shaman.name][key] then
					count = count + Mark(found, shaman.name, element, { kind = "unknown" })
				elseif shaman.online ~= false then
					placed[#placed + 1] = { shaman = shaman, element = element, totem = Totems.byKey[key] }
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
				kind = "exclusive" -- also applies to one shaman's own Fire and Air totems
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
