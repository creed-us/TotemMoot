local _, ns = ...

--- The example raid shown by /moot test, for trying the board without a group.

local Preview = {}
ns.Preview = Preview

local Roster = ns.Roster

local OWN_CHOICE = ns.Assignments.OWN_CHOICE

-- Five raid groups with a typical layout: Enhancement shamans with melee, Elemental with
-- casters, and Restoration in the remaining groups. Group 3 has no shaman, and group 5 has all the
-- group-only totems that Preview.ENCOUNTER recommends. The list is taller than the board and has
-- to scroll. The player is added to the melee group as a healer with nothing assigned. The plan
-- contains warnings of every severity:
--
--   high    Flametongue and Windfury are both assigned, and Strength of Earth is assigned twice
--   medium  Disease Cleansing is assigned to a healer who hasn't learned it
--   low     two shamans in the same group have Tremor
--
-- One shaman doesn't follow group assignments, one has locked Mana Spring and one doesn't have the addon. None of the
-- shamans has the tank role, which the board also supports.
local SHAMANS = {
	-- Melee
	{
		name = "Stormhoof Ashmane",
		group = 1,
		role = "DAMAGER",
		addon = true,
		ignores = true,
		air = "windfury",
		earth = "strength",
		fire = "searing",
	},
	-- Hunters and more melee
	{
		name = "Tidecaller Reedwind",
		group = 2,
		role = "HEALER",
		addon = true,
		air = "graceofair",
		earth = "tremor",
		water = "manaspring",
		locks = { water = "manaspring" },
		fire = OWN_CHOICE,
	},
	-- Healers
	{ name = "Rainsong Palehoof", group = 4, role = "HEALER", earth = "tremor", water = "poisoncleansing" },
	{
		name = "Galecrest Ironroot",
		group = 4,
		role = "HEALER",
		addon = true,
		unlearned = "diseasecleansing",
		earth = "tremor",
		water = "diseasecleansing",
		fire = OWN_CHOICE,
	},
	-- Casters
	{
		name = "Emberfist Duskhorn",
		group = 5,
		rank = Roster.ASSISTANT,
		role = "DAMAGER",
		addon = true,
		air = "grounding",
		earth = "strength",
		water = "poisoncleansing",
		fire = "flametongue",
	},
	{
		name = "Mistcaller Longstride",
		group = 5,
		role = "HEALER",
		addon = true,
		earth = "tremor",
		water = "manaspring",
		fire = OWN_CHOICE,
	},
}

--- The members of group 3. The board lists a group without shamans only if it has members. They can be marked
-- as covering a resistance.
local NOT_SHAMANS = {
	{ name = "Duskwhisper Starfall", class = "HUNTER", role = "DAMAGER" },
	{ name = "Dawnmane Sunhoof", class = "PALADIN", role = "HEALER" },
}

--- The encounter selected until the player picks one. The example plan covers part of its
-- recommendations.
Preview.ENCOUNTER = 3349 -- The Wild King

function Preview.Create()
	local me = Roster.UnitFullName("player") or "You"
	local now = GetServerTime()
	local roster = { members = {}, shamans = {}, me = me, inGroup = true, inRaid = true }
	local plan, known, notFollowing = ns.Assignments.New(), {}, {}

	local function Add(name, group, rank, role, class)
		local isShaman = class == "SHAMAN"
		local member = {
			name = name,
			group = group,
			rank = rank,
			role = role,
			online = true,
			class = class,
			isShaman = isShaman,
		}
		roster.members[name] = member
		if isShaman then
			table.insert(roster.shamans, member)
		end
	end

	Add(me, 1, Roster.LEADER, "HEALER", ns.isShaman and "SHAMAN" or nil)
	if ns.isShaman then
		known[me] = {}
		for key in pairs(ns.Totems.byKey) do
			known[me][key] = true
		end
	end
	for _, entry in ipairs(NOT_SHAMANS) do
		Add(entry.name, 3, Roster.MEMBER, entry.role, entry.class)
	end
	for index, entry in ipairs(SHAMANS) do
		local name = entry.name
		Add(name, entry.group, entry.rank or Roster.MEMBER, entry.role, "SHAMAN")
		for _, element in ipairs(ns.Totems.ELEMENTS) do
			if entry[element] then
				plan:Set(name, element, entry[element], index % 2 == 0 and "Emberfist Duskhorn" or me, now - index * 95)
			end
		end
		plan:SetLocks(name, entry.locks)
		notFollowing[name] = entry.ignores
		if entry.addon then
			known[name] = {}
			for key in pairs(ns.Totems.byKey) do
				known[name][key] = key ~= entry.unlearned or nil
			end
		end
	end
	return {
		roster = roster,
		plan = plan,
		covers = ns.Assignments.New(),
		known = known,
		notFollowing = notFollowing,
		versions = {},
	}
end
