local _, ns = ...

--- Finds clashing and wasted assignments. This file makes no game calls.

local Conflicts = {}
ns.Conflicts = Conflicts

local Totems = ns.Totems

-- If a slot has more than one problem, the most severe is reported. If they are equally severe, it
-- is the one with the lowest number in PRIORITY.
local SEVERITY = { high = 1, medium = 2, low = 3 }
local PRIORITY = { unknown = 1, avoid = 2, duplicate = 3, exclusive = 4, repeated = 5 }

local function IsWorse(a, b)
	if a.severity ~= b.severity then
		return SEVERITY[a.severity] < SEVERITY[b.severity]
	end
	return PRIORITY[a.kind] < PRIORITY[b.kind]
end

--- Records a problem. Returns 1 if the slot had none before, otherwise 0.
local function Mark(found, name, element, problem)
	found[name] = found[name] or {}
	local current = found[name][element]
	if not current or IsWorse(problem, current) then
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

--- Returns the kind and severity of the problem between two totems whose reach overlaps, or nil.
local function Compare(a, b)
	if a == b and a.shared then
		return "duplicate", a.reach == "raid" and "high" or "medium"
	elseif a == b and a.reach == "group" then
		return "repeated", "low"
	elseif Excludes(a, b) then
		return "exclusive", "high" -- also applies to one shaman's own Fire and Air totems
	end
	return nil
end

--- Finds the problems in a plan.
--
--   shamans  array of { name, group, online }
--   known    [name] = set of totem keys, or nil if that shaman's totems aren't known
--   avoid    optional set of totem keys to avoid on the selected encounter
--   covers   optional; the Paladins and Hunters who cover a totem on it, see Covers.Find
--
-- Returns two values: found[name][element] = { kind, severity, other = the other shaman, totem =
-- their totem }, and the number of slots with a problem. Kinds and their severity:
--   exclusive  high    the two totems overwrite each other
--   duplicate  high    another shaman's copy of a raid-wide buff, or a Paladin's or Hunter's, covers the
--                      same players
--              medium  the same for a buff that only affects the group
--   avoid      medium  the totem makes this encounter harder
--   unknown    medium  the shaman hasn't learned the totem
--   repeated   low     another shaman in the group has the same totem. It gives no lasting buff, so
--                      the second one may help or may be wasted
function Conflicts.Find(shamans, assignments, known, avoid, covers)
	local found, count = {}, 0
	local placed = {} -- totems that can take effect; leaves out offline shamans and totems they haven't learned

	for _, shaman in ipairs(shamans) do
		for _, element in ipairs(Totems.ELEMENTS) do
			local key = assignments:Totem(shaman.name, element)
			if key then
				if known[shaman.name] and not known[shaman.name][key] then
					count = count + Mark(found, shaman.name, element, { kind = "unknown", severity = "medium" })
				elseif shaman.online ~= false then
					placed[#placed + 1] = { shaman = shaman, element = element, totem = Totems.byKey[key] }
					if covers and covers[key] then
						local problem = { kind = "duplicate", severity = "high", other = covers[key].name, totem = key }
						count = count + Mark(found, shaman.name, element, problem)
					end
				end
				if avoid and avoid[key] then
					count = count + Mark(found, shaman.name, element, { kind = "avoid", severity = "medium" })
				end
			end
		end
	end

	for i = 1, #placed do
		for j = i + 1, #placed do
			local a, b = placed[i], placed[j]
			local kind, severity = Compare(a.totem, b.totem)
			if kind and Overlap(a, b) then
				count = count
					+ Mark(
						found,
						a.shaman.name,
						a.element,
						{ kind = kind, severity = severity, other = b.shaman.name, totem = b.totem.key }
					)
				count = count
					+ Mark(
						found,
						b.shaman.name,
						b.element,
						{ kind = kind, severity = severity, other = a.shaman.name, totem = a.totem.key }
					)
			end
		end
	end
	return found, count
end
