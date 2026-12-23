local _, ns = ...

--- A made-up raid for trying the board without a group: /moot test.

local Preview = {}
ns.Preview = Preview

local Roster = ns.Roster

local OWN_CHOICE = ns.Assignments.OWN_CHOICE

-- Four groups set up as raids tend to be: Enhancement with the melee, Elemental with the
-- casters and Restoration everywhere else. The player joins the melee as a healer, with
-- nothing assigned yet. The plan has the usual mistakes, one for each kind of warning:
--   Flametongue would overwrite Windfury
--   Strength of Earth is assigned twice
--   Disease Cleansing was given to a healer who hasn't learned it
-- No example shaman tanks, but the board shows that role like any other.
local SHAMANS = {
	-- Melee
	{ name = "Stormhoof Ashmane", group = 1, role = "DAMAGER", addon = true,
		air = "windfury", earth = "strength", fire = "searing" },
	-- Hunters and more melee
	{ name = "Tidecaller Reedwind", group = 2, role = "HEALER", addon = true,
		air = "graceofair", earth = "tremor", water = "manaspring", fire = OWN_CHOICE },
	-- Casters
	{ name = "Emberfist Duskhorn", group = 3, rank = Roster.ASSISTANT, role = "DAMAGER", addon = true,
		air = "grounding", earth = "stoneskin", water = "manaspring", fire = "flametongue" },
	-- Healers
	{ name = "Rainsong Palehoof", group = 4, role = "HEALER",
		earth = "strength", water = "poisoncleansing" },
	{ name = "Galecrest Ironroot", group = 4, role = "HEALER", addon = true, unlearned = "diseasecleansing",
		earth = "tremor", water = "diseasecleansing", fire = OWN_CHOICE },
}

--- Shown until the player picks one. Its recommendations are partly covered in the example.
Preview.ENCOUNTER = 3349 -- The Wild King

function Preview.Create()
	local me = Roster.UnitFullName("player") or "You"
	local now = GetServerTime()
	local roster = { members = {}, shamans = {}, me = me, inGroup = true, inRaid = true }
	local plan, known = ns.Assignments.New(), {}

	local function Add(name, group, rank, role, isShaman)
		local member = { name = name, group = group, rank = rank, role = role, online = true, isShaman = isShaman }
		roster.members[name] = member
		if isShaman then
			table.insert(roster.shamans, member)
		end
	end

	Add(me, 1, Roster.LEADER, "HEALER", ns.isShaman)
	if ns.isShaman then
		known[me] = {}
		for key in pairs(ns.Totems.byKey) do
			known[me][key] = true
		end
	end
	for index, entry in ipairs(SHAMANS) do
		local name = entry.name
		Add(name, entry.group, entry.rank or Roster.MEMBER, entry.role, true)
		for _, element in ipairs(ns.Totems.ELEMENTS) do
			if entry[element] then
				plan:Set(name, element, entry[element], index % 2 == 0 and "Emberfist Duskhorn" or me, now - index * 95)
			end
		end
		if entry.addon then
			known[name] = {}
			for key in pairs(ns.Totems.byKey) do
				known[name][key] = key ~= entry.unlearned or nil
			end
		end
	end
	return { roster = roster, plan = plan, known = known }
end
